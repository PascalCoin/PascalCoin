unit UPascToolInspect;

{ Copyright (c) 2026 by Herman Schoenfeld

  Distributed under the MIT software license, see the accompanying file LICENSE
  or visit http://www.opensource.org/licenses/mit-license.php.

  This unit is a part of the PascalCoin Project, an infinitely scalable
  cryptocurrency. Find us here:
  Web: https://www.pascalcoin.org
  Source: https://github.com/PascalCoin/PascalCoin

  THIS LICENSE HEADER MUST NOT BE REMOVED.

}

{ Read-only inspection of the safebox, checkpoint and block files a command
  names: what each holds, and tab-separated dumps of blocks, operations and
  headers for comparing nodes. Nothing here writes to an inspected file. }

{$IFDEF FPC}
  {$mode delphi}
{$ENDIF}

interface

procedure ShowFileInfo(const AFiles: array of String);
procedure DumpBlocks(const ABlockFile: String; AFrom, ATo: Int64; const AOutDir: String);
procedure DumpHeaders(const ASafeboxFile: String; AFrom, ATo: Int64; const AOutFile: String);

implementation

uses
  Classes, SysUtils, DateUtils, Math, UCrypto, UBaseTypes, UPCDataTypes, UAccounts, UBlockChain,
  UPCAbstractMem, UPascToolCommon;

const
  CT_HeaderColumns = 'block'#9'utc'#9'ts'#9'target'#9'nonce'#9'protocol'#9'reward'#9'fee'#9'miner_key'#9'payload'#9'payload_hex'#9'proof_of_work'#9'previous_proof_of_work'#9'operations_hash'#9'initial_safe_box_hash';

function PrintableText(const S: String): String;
var
  I: Integer;
begin
  Result := S;
  for I := 1 to Length(Result) do
    if Result[I] < ' ' then Result[I] := '.';
end;

function MinerKeyId(const AKey: TAccountKey): String;
begin
  Result := Copy(ToHex(TCrypto.DoSha256(TAccountComp.AccountKey2RawString(AKey))), 1, 16);
end;

function HeaderLine(const ABlock: TOperationBlock): String;
begin
  Result := Format('%d'#9'%s'#9'%d'#9'%.8x'#9'%d'#9'%d'#9'%d'#9'%d'#9'%s'#9'%s'#9'%s'#9'%s'#9'%s'#9'%s'#9'%s',
    [ABlock.block, FormatDateTime('yyyy-mm-dd hh:nn:ss', UnixToDateTime(ABlock.timestamp)), ABlock.timestamp,
     ABlock.compact_target, ABlock.nonce, ABlock.protocol_version, ABlock.reward, ABlock.fee,
     MinerKeyId(ABlock.account_key), PrintableText(ABlock.block_payload.ToPrintable), ToHex(ABlock.block_payload),
     ToHex(ABlock.proof_of_work), ToHex(ABlock.previous_proof_of_work), ToHex(ABlock.operations_hash),
     ToHex(ABlock.initial_safe_box_hash)]);
end;

procedure ShowSafeboxFile(const AFileName: String);
var
  LMem: TPCAbstractMem;
  LLast: TOperationBlock;
begin
  LMem := OpenHeaderFile(AFileName);
  try
    Write(Format('%s: headers for blocks 0..%d', [AFileName, LMem.BlocksCount - 1]));
    if LMem.BlocksCount > 0 then begin
      LLast := LMem.GetBlockInfo(LMem.BlocksCount - 1).operationBlock;
      Write('  last proof ', ToHex(LLast.proof_of_work));
    end;
    WriteLn('  aggregated hashrate ', LMem.AggregatedHashrate.ToDecimal);
  finally
    LMem.Free;
  end;
end;

procedure ShowBlockFile(const AFileName: String);
var
  LStore: TStorage;
begin
  LStore := OpenBlockFile(AFileName, True);
  try
    WriteLn(Format('%s: stores blocks %d..%d (the range may have gaps)', [AFileName, LStore.FirstBlock, LStore.LastBlock]));
  finally
    LStore.Free;
  end;
end;

{ Reports each named file by its extension: .am_safebox for a safebox or
  checkpoint, .am_blocks or .blocks for a block file. }
procedure ShowFileInfo(const AFiles: array of String);
var
  I: Integer;
begin
  for I := Low(AFiles) to High(AFiles) do
    if SameText(ExtractFileExt(AFiles[I]), CT_PascTool_SafeboxExt) then ShowSafeboxFile(AFiles[I])
    else ShowBlockFile(AFiles[I]);
end;

procedure WriteRawBlock(AOps: TPCOperationsComp; const AFileName: String);
var
  LStream: TFileStream;
begin
  LStream := TFileStream.Create(AFileName, fmCreate);
  try
    AOps.SaveBlockToStream(False, LStream);
  finally
    LStream.Free;
  end;
end;

procedure DumpBlocks(const ABlockFile: String; AFrom, ATo: Int64; const AOutDir: String);
var
  LStore: TStorage;
  LOps: TPCOperationsComp;
  LBlocks, LOperations: TStringList;
  I: Int64;
  J: Integer;
begin
  if DirectoryExists(AOutDir) then raise EPascTool.Create('The output folder must not exist yet: ' + AOutDir);
  LStore := OpenBlockFile(ABlockFile, True);
  ForceDirectories(JoinPath(AOutDir, 'raw'));
  LOps := TPCOperationsComp.Create(nil);
  LBlocks := TStringList.Create;
  LOperations := TStringList.Create;
  try
    LBlocks.Add('stored'#9 + CT_HeaderColumns + #9'operations');
    LOperations.Add('block'#9'index'#9'optype'#9'ophash'#9'text');
    for I := AFrom to ATo do begin
      if not LStore.LoadBlockChainBlock(LOps, I) then begin
        LBlocks.Add('missing'#9 + IntToStr(I));
        Continue;
      end;
      LBlocks.Add('yes'#9 + HeaderLine(LOps.OperationBlock) + #9 + IntToStr(LOps.Count));
      for J := 0 to LOps.Count - 1 do
        LOperations.Add(Format('%d'#9'%d'#9'%d'#9'%s'#9'%s', [I, J, LOps.Operation[J].OpType,
          ToHex(TPCOperation.OperationHashValid(LOps.Operation[J], I)), PrintableText(LOps.Operation[J].ToString)]));
      WriteRawBlock(LOps, JoinPath(JoinPath(AOutDir, 'raw'), 'block_' + IntToStr(I) + '.bin'));
    end;
    LBlocks.SaveToFile(JoinPath(AOutDir, 'blocks.tsv'));
    LOperations.SaveToFile(JoinPath(AOutDir, 'operations.tsv'));
    WriteLn(Format('Wrote %d block rows and %d operation rows to %s', [LBlocks.Count - 1, LOperations.Count - 1, AOutDir]));
  finally
    LOperations.Free;
    LBlocks.Free;
    LOps.Free;
    LStore.Free;
  end;
end;

procedure DumpHeaders(const ASafeboxFile: String; AFrom, ATo: Int64; const AOutFile: String);
var
  LMem: TPCAbstractMem;
  LOut: TStringList;
  LInfo: TOperationBlockExt;
  I: Int64;
begin
  if FileExists(AOutFile) then raise EPascTool.Create('The output file must not exist yet: ' + AOutFile);
  LMem := OpenHeaderFile(ASafeboxFile);
  LOut := TStringList.Create;
  try
    LOut.Add(CT_HeaderColumns + #9'accumulated_work');
    for I := Max(AFrom, 0) to Min(ATo, Int64(LMem.BlocksCount) - 1) do begin
      LInfo := LMem.GetBlockInfo(I);
      LOut.Add(HeaderLine(LInfo.operationBlock) + #9 + IntToStr(LInfo.accumulatedWork));
    end;
    LOut.SaveToFile(AOutFile);
    WriteLn(Format('Wrote %d header rows to %s', [LOut.Count - 1, AOutFile]));
  finally
    LOut.Free;
    LMem.Free;
  end;
end;

end.
