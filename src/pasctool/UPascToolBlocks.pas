unit UPascToolBlocks;

{ Copyright (c) 2026 by Herman Schoenfeld

  Distributed under the MIT software license, see the accompanying file LICENSE
  or visit http://www.opensource.org/licenses/mit-license.php.

  This unit is a part of the PascalCoin Project, an infinitely scalable
  cryptocurrency. Find us here:
  Web: https://www.pascalcoin.org
  Source: https://github.com/PascalCoin/PascalCoin

  THIS LICENSE HEADER MUST NOT BE REMOVED.

}

{ Block packages: moving full blocks between nodes that already agree on the
  block headers, so that a node holding only headers for a range (because it
  started from a checkpoint) can store and serve those blocks again.

  A package is a folder with manifest.tsv and one file per block in the network
  encoding (TPCOperationsComp.SaveBlockToStream). The receiving node trusts
  nothing in it: every block must equal the header in a safebox or checkpoint
  file the user names, and its operations must hash to that header's
  operations_hash. Every command names the exact block and header files it
  reads or writes. Replay re-executes
  the blocks from a checkpoint and checks each resulting account state.

  Public types in this unit:
  | Type | Purpose |
  |---|---|
  | TBlockPackageEntry | One manifest row: block number, relative file name and SHA-256 of the file. |
}

{$IFDEF FPC}
  {$mode delphi}
{$ENDIF}

interface

uses
  Classes, SysUtils, Generics.Collections, UBlockChain;

type
  TBlockPackageEntry = record
    Block: Int64;
    FileName: String;
    Sha256: String;
  end;

function ReadBlockPackage(const APackageDir: String): TArray<TBlockPackageEntry>;
function LoadPackageBlock(const APackageDir: String; const AEntry: TBlockPackageEntry; AOps: TPCOperationsComp; var AError: String): Boolean;
procedure ExportBlocks(const ABlockFile: String; AFrom, ATo: Int64; const APackageDir: String);
function VerifyBlocks(const AHeaderFile, ABlockFile, APackageDir: String; AWrite: Boolean): Boolean;
function ReplayBlocks(const ACheckpoint, AHeaderFile, APackageDir, AWorkDir: String): Boolean;
function ServeCheckBlocks(const ABlockFile, APackageDir: String): Boolean;
procedure TruncateBlocks(const ABlockFile: String; AFromBlock: Cardinal);

implementation

uses
  UBaseTypes, UPCDataTypes, UPCAbstractMem, UAbstractMemBlockchainStorage, UPascToolCommon, UPascToolNode;

const
  CT_Manifest = 'manifest.tsv';
  CT_ManifestHeader = 'block'#9'file'#9'sha256'#9'proof_of_work'#9'operations_hash'#9'initial_safe_box_hash'#9'operations';

function ReadBlockPackage(const APackageDir: String): TArray<TBlockPackageEntry>;
var
  LLines, LCols: TStringList;
  I: Integer;
begin
  Result := nil;
  LLines := TStringList.Create;
  LCols := TStringList.Create;
  try
    LLines.LoadFromFile(JoinPath(APackageDir, CT_Manifest));
    if (LLines.Count < 2) or (LLines[0] <> CT_ManifestHeader) then
      raise EPascTool.Create('Not a block package: ' + APackageDir);
    LCols.Delimiter := #9;
    LCols.StrictDelimiter := True;
    SetLength(Result, LLines.Count - 1);
    for I := 1 to LLines.Count - 1 do begin
      LCols.DelimitedText := LLines[I];
      Result[I - 1].Block := StrToInt64(LCols[0]);
      Result[I - 1].FileName := LCols[1];
      Result[I - 1].Sha256 := LCols[2];
      if (I > 1) and (Result[I - 1].Block <> Result[I - 2].Block + 1) then
        raise EPascTool.Create('Package manifest is not a contiguous block range');
    end;
  finally
    LCols.Free;
    LLines.Free;
  end;
end;

function LoadPackageBlock(const APackageDir: String; const AEntry: TBlockPackageEntry; AOps: TPCOperationsComp; var AError: String): Boolean;
var
  LBytes: TBytes;
  LStream: TMemoryStream;
begin
  Result := False;
  AOps.Clear(True);
  LBytes := ReadFileBytes(JoinPath(APackageDir, StringReplace(AEntry.FileName, '/', PathDelim, [rfReplaceAll])));
  if not SameText(BytesSha256Hex(LBytes), AEntry.Sha256) then begin
    AError := 'file checksum differs from the manifest';
    Exit;
  end;
  LStream := TMemoryStream.Create;
  try
    if Length(LBytes) > 0 then LStream.WriteBuffer(LBytes[0], Length(LBytes));
    LStream.Position := 0;
    if not AOps.LoadBlockFromStream(LStream, AError) then begin
      AError := 'cannot decode block: ' + AError;
      Exit;
    end;
  finally
    LStream.Free;
  end;
  if AOps.OperationBlock.block <> AEntry.Block then begin
    AError := Format('file holds block %d', [AOps.OperationBlock.block]);
    Exit;
  end;
  Result := True;
end;

procedure WriteBytesFile(const AFileName: String; const ABytes: TBytes);
var
  LStream: TFileStream;
begin
  LStream := TFileStream.Create(AFileName, fmCreate);
  try
    if Length(ABytes) > 0 then LStream.WriteBuffer(ABytes[0], Length(ABytes));
  finally
    LStream.Free;
  end;
end;

procedure ExportBlocks(const ABlockFile: String; AFrom, ATo: Int64; const APackageDir: String);
var
  LStore: TStorage;
  LOps, LCheck: TPCOperationsComp;
  LManifest: TStringList;
  LStream: TMemoryStream;
  LBytes: TBytes;
  LError, LName: String;
  I: Int64;
begin
  if ATo < AFrom then raise EPascTool.Create('Empty block range');
  LError := '';
  if DirectoryExists(APackageDir) then raise EPascTool.Create('The package folder must not exist yet: ' + APackageDir);
  LStore := OpenBlockFile(ABlockFile, True);
  ForceDirectories(JoinPath(APackageDir, 'blocks'));
  LOps := TPCOperationsComp.Create(nil);
  LCheck := TPCOperationsComp.Create(nil);
  LManifest := TStringList.Create;
  try
    LManifest.Add(CT_ManifestHeader);
    for I := AFrom to ATo do begin
      if not LStore.LoadBlockChainBlock(LOps, I) then
        raise EPascTool.CreateFmt('Block %d is not stored in %s', [I, ABlockFile]);
      LStream := TMemoryStream.Create;
      try
        LOps.SaveBlockToStream(False, LStream);
        SetLength(LBytes, LStream.Size);
        Move(LStream.Memory^, LBytes[0], LStream.Size);
        // Reload and hash here, so a bad export is caught before it reaches anyone.
        LStream.Position := 0;
        LCheck.Clear(True);
        if not LCheck.LoadBlockFromStream(LStream, LError) then
          raise EPascTool.CreateFmt('Block %d does not reload: %s', [I, LError]);
      finally
        LStream.Free;
      end;
      if TBaseType.BinStrComp(LCheck.OperationsHashTree.HashTree, LOps.OperationBlock.operations_hash) <> 0 then
        raise EPascTool.CreateFmt('Block %d operations do not match its own operations_hash', [I]);
      LName := 'blocks/' + IntToStr(I) + '.blk';
      WriteBytesFile(JoinPath(APackageDir, StringReplace(LName, '/', PathDelim, [rfReplaceAll])), LBytes);
      LManifest.Add(Format('%d'#9'%s'#9'%s'#9'%s'#9'%s'#9'%s'#9'%d', [I, LName, BytesSha256Hex(LBytes),
        ToHex(LOps.OperationBlock.proof_of_work), ToHex(LOps.OperationBlock.operations_hash),
        ToHex(LOps.OperationBlock.initial_safe_box_hash), LOps.Count]));
    end;
    LManifest.SaveToFile(JoinPath(APackageDir, CT_Manifest));
    WriteLn(Format('Exported blocks %d..%d (%d blocks) to %s', [AFrom, ATo, ATo - AFrom + 1, APackageDir]));
  finally
    LManifest.Free;
    LCheck.Free;
    LOps.Free;
    LStore.Free;
  end;
end;

{ Returns the reason a package block does not belong to the node, or ''. }
function CheckAgainstHeader(AOps: TPCOperationsComp; AMem: TPCAbstractMem; ABlock: Int64): String;
var
  LHeader: TOperationBlock;
begin
  Result := '';
  if ABlock >= AMem.BlocksCount then begin
    Result := 'the header file has no header for this block';
    Exit;
  end;
  LHeader := AMem.GetBlockInfo(ABlock).operationBlock;
  if TBaseType.BinStrComp(AOps.OperationBlock.proof_of_work, LHeader.proof_of_work) <> 0 then
    Result := 'a different block: package proof ' + ToHex(AOps.OperationBlock.proof_of_work) +
      ', header proof ' + ToHex(LHeader.proof_of_work)
  else if not TPCOperationsComp.EqualsOperationBlock(AOps.OperationBlock, LHeader) then
    Result := 'header fields differ from the header file, although the proof is the same'
  else if TBaseType.BinStrComp(AOps.OperationsHashTree.HashTree, LHeader.operations_hash) <> 0 then
    Result := 'operations do not hash to the header''s operations_hash';
end;

function VerifyBlocks(const AHeaderFile, ABlockFile, APackageDir: String; AWrite: Boolean): Boolean;
var
  LEntries: TArray<TBlockPackageEntry>;
  LMem: TPCAbstractMem;
  LAm: TStorage;
  LOps, LStored: TPCOperationsComp;
  LMissing: TList<Integer>;
  LError: String;
  I, LFailed, LStoredSame, LOpsTotal: Integer;
begin
  // Only the 5.x store accepts blocks out of order, so import writes only there.
  if AWrite and IsLegacyBlockFile(ABlockFile) then
    raise EPascTool.Create('import writes only to a ' + CT_PascTool_BlocksExt + ' file: ' + ABlockFile);
  LEntries := ReadBlockPackage(APackageDir);
  LMem := OpenHeaderFile(AHeaderFile);
  LAm := nil;
  LOps := TPCOperationsComp.Create(nil);
  LStored := TPCOperationsComp.Create(nil);
  LMissing := TList<Integer>.Create;
  try
    LAm := OpenBlockFile(ABlockFile, not AWrite);
    WriteLn(Format('Headers: %s holds blocks 0..%d', [AHeaderFile, LMem.BlocksCount - 1]));
    WriteLn(Format('Blocks:  %s stores blocks %d..%d', [ABlockFile, LAm.FirstBlock, LAm.LastBlock]));
    WriteLn(Format('Package: blocks %d..%d (%d blocks)',
      [LEntries[0].Block, LEntries[High(LEntries)].Block, Length(LEntries)]));
    LFailed := 0;
    LStoredSame := 0;
    LOpsTotal := 0;
    for I := 0 to High(LEntries) do begin
      LError := '';
      if LoadPackageBlock(APackageDir, LEntries[I], LOps, LError) then
        LError := CheckAgainstHeader(LOps, LMem, LEntries[I].Block);
      if (LError = '') and LAm.BlockExists(LEntries[I].Block) then begin
        if LAm.LoadBlockChainBlock(LStored, LEntries[I].Block) and
           TPCOperationsComp.EqualsOperationBlock(LStored.OperationBlock, LOps.OperationBlock) and
           (LStored.Count = LOps.Count) then Inc(LStoredSame)
        else LError := 'the block file already stores a different block at this height';
      end else if LError = '' then begin
        LMissing.Add(I);
        Inc(LOpsTotal, LOps.Count);
      end;
      if LError <> '' then begin
        Inc(LFailed);
        WriteLn(Format('  FAIL block %d: %s', [LEntries[I].Block, LError]));
      end;
    end;
    WriteLn(Format('Checked %d blocks: %d match and are missing from the block file (%d operations), %d already stored, %d failed',
      [Length(LEntries), LMissing.Count, LOpsTotal, LStoredSame, LFailed]));
    Result := LFailed = 0;
    if not Result then begin
      WriteLn('Nothing written.');
      Exit;
    end;
    if not AWrite then begin
      WriteLn('Verify passed. Run import with the same files and --write to store the missing blocks.');
      Exit;
    end;
    for I in LMissing do begin
      if not LoadPackageBlock(APackageDir, LEntries[I], LOps, LError) then
        raise EPascTool.CreateFmt('Block %d changed during import: %s', [LEntries[I].Block, LError]);
      LAm.SaveBlockChainBlock(LOps);
    end;
    WriteLn(Format('Stored %d blocks.', [LMissing.Count]));
  finally
    LMissing.Free;
    LStored.Free;
    LOps.Free;
    LAm.Free;
    LMem.Free;
  end;
  if AWrite and Result then begin
    // Read every package block back through a fresh read-only open.
    LAm := OpenBlockFile(ABlockFile, True);
    LOps := TPCOperationsComp.Create(nil);
    try
      for I := 0 to High(LEntries) do
        if not LAm.LoadBlockChainBlock(LOps, LEntries[I].Block) then
          raise EPascTool.CreateFmt('Block %d cannot be read back after import', [LEntries[I].Block]);
      WriteLn(Format('Read back blocks %d..%d. Stored blocks now %d..%d.',
        [LEntries[0].Block, LEntries[High(LEntries)].Block, LAm.FirstBlock, LAm.LastBlock]));
    finally
      LOps.Free;
      LAm.Free;
    end;
  end;
end;

function CheckpointBlocksCount(const AFileName: String): Int64;
var
  LCount: Integer;
begin
  if not SameText(ExtractFileExt(AFileName), '.am_safebox') then
    raise EPascTool.Create('Replay needs a 5.x .am_safebox checkpoint: ' + AFileName);
  if not TPCAbstractMem.AnalyzeFile(AFileName, LCount) then
    raise EPascTool.Create('Cannot read checkpoint ' + AFileName);
  Result := LCount;
end;

function ReplayBlocks(const ACheckpoint, AHeaderFile, APackageDir, AWorkDir: String): Boolean;
var
  LEntries: TArray<TBlockPackageEntry>;
  LStart, LLast, LReached, N: Int64;
  LWorkData, LError: String;
  LAm: TAbstractMemBlockchainStorage;
  LOps: TPCOperationsComp;
  LMem: TPCAbstractMem;
  LNode: TPascToolIsolatedNode;
  LExpected: TRawBytes;
  I, LMismatch: Integer;
begin
  Result := False;
  RequireFile(ACheckpoint, CT_PascTool_SafeboxExt, 'a checkpoint');
  RequireFile(AHeaderFile, CT_PascTool_SafeboxExt, 'a safebox or checkpoint');
  LEntries := ReadBlockPackage(APackageDir);
  LLast := LEntries[High(LEntries)].Block;
  LStart := CheckpointBlocksCount(ACheckpoint);
  WriteLn(Format('Checkpoint holds blocks 0..%d, so replay starts at block %d', [LStart - 1, LStart]));
  if (LStart < LEntries[0].Block) or (LStart > LLast) then
    raise EPascTool.CreateFmt('The package (%d..%d) must contain block %d', [LEntries[0].Block, LLast, LStart]);
  LWorkData := CreateWorkFolder(AWorkDir);
  LError := '';
  WriteLn('Copying the checkpoint into ', LWorkData);
  CopyFileContents(ACheckpoint, JoinPath(LWorkData, CT_PascTool_WorkSafeboxFile));
  // The work folder gets only the package blocks from the checkpoint onwards.
  LAm := CreateBlockFile(JoinPath(LWorkData, CT_PascTool_WorkBlocksFile));
  LOps := TPCOperationsComp.Create(nil);
  try
    for I := 0 to High(LEntries) do
      if LEntries[I].Block >= LStart then begin
        if not LoadPackageBlock(APackageDir, LEntries[I], LOps, LError) then
          raise EPascTool.CreateFmt('Block %d: %s', [LEntries[I].Block, LError]);
        LAm.SaveBlockChainBlock(LOps);
      end;
  finally
    LOps.Free;
    LAm.Free;
  end;
  LMem := OpenHeaderFile(AHeaderFile);
  try
    WriteLn(Format('Replaying blocks %d..%d with full validation...', [LStart, LLast]));
    LNode := TPascToolIsolatedNode.Create(ExcludeTrailingPathDelimiter(AWorkDir), 'pasctool-replay.log', TAbstractMemBlockchainStorage, '');
    try
      LReached := Int64(LNode.Node.Bank.BlocksCount) - 1;
      if LReached <> LLast then begin
        WriteLn(Format('FAIL: replay stopped after block %d; block %d was rejected (see %s)',
          [LReached, LReached + 1, IncludeTrailingPathDelimiter(AWorkDir) + 'pasctool-replay.log']));
        Exit;
      end;
      LMismatch := 0;
      for N := LStart to LLast do
        if (N >= LMem.BlocksCount) or
           not TPCOperationsComp.EqualsOperationBlock(LNode.Node.Bank.SafeBox.GetBlockInfo(N), LMem.GetBlockInfo(N).operationBlock) then begin
          Inc(LMismatch);
          WriteLn(Format('  FAIL block %d: replayed header differs from the header file', [N]));
        end;
      if LMismatch > 0 then Exit;
      WriteLn(Format('Replayed %d blocks: each was accepted and equals the header file.', [LLast - LStart + 1]));
      WriteLn('Each block''s starting account state matched its header, through block ', LLast, '.');
      WriteLn('Account state after block ', LLast, ': ', ToHex(LNode.Node.Bank.SafeBox.SafeBoxHash));
      if LMem.BlocksCount > LLast + 1 then begin
        LExpected := LMem.GetBlockInfo(LLast + 1).operationBlock.initial_safe_box_hash;
        if TBaseType.BinStrComp(LNode.Node.Bank.SafeBox.SafeBoxHash, LExpected) <> 0 then begin
          WriteLn('FAIL: the header file''s header for block ', LLast + 1, ' expects ', ToHex(LExpected));
          Exit;
        end;
        WriteLn('It matches the starting account state in the header file''s header for block ', LLast + 1, '.');
      end else
        WriteLn('The header file has no header after block ', LLast, ', so that final state is not compared.');
      Result := True;
    finally
      LNode.Free;
    end;
  finally
    LMem.Free;
  end;
end;

{ The GET_BLOCKS handler answers each request with Bank.LoadOperations, which
  reads Storage.LoadBlockChainBlock, and sends SaveBlockToStream(false). This
  runs that read and encoding on the named block file. }
function ServeCheckBlocks(const ABlockFile, APackageDir: String): Boolean;
var
  LEntries: TArray<TBlockPackageEntry>;
  LStore: TStorage;
  LOps: TPCOperationsComp;
  LStream: TMemoryStream;
  I, LOk, LMissing, LDiffer: Integer;
begin
  LEntries := ReadBlockPackage(APackageDir);
  LStore := OpenBlockFile(ABlockFile, True);
  LOps := TPCOperationsComp.Create(nil);
  try
    WriteLn(Format('Blocks: %s stores blocks %d..%d', [ABlockFile, LStore.FirstBlock, LStore.LastBlock]));
    LOk := 0;
    LMissing := 0;
    LDiffer := 0;
    for I := 0 to High(LEntries) do begin
      if not LStore.LoadBlockChainBlock(LOps, LEntries[I].Block) then begin
        Inc(LMissing);
        if LMissing <= 3 then WriteLn('  would answer: Operations of block:', LEntries[I].Block, ' not found');
        Continue;
      end;
      LStream := TMemoryStream.Create;
      try
        LOps.SaveBlockToStream(False, LStream);
        if SameText(StreamSha256Hex(LStream), LEntries[I].Sha256) then Inc(LOk)
        else begin
          Inc(LDiffer);
          WriteLn('  block ', LEntries[I].Block, ': the bytes a node would send differ from the package');
        end;
      finally
        LStream.Free;
      end;
    end;
    WriteLn(Format('A node reading this file would serve %d of %d package blocks byte-identical; %d not found, %d different',
      [LOk, Length(LEntries), LMissing, LDiffer]));
    Result := (LMissing = 0) and (LDiffer = 0);
  finally
    LOps.Free;
    LStore.Free;
  end;
end;

procedure TruncateBlocks(const ABlockFile: String; AFromBlock: Cardinal);
var
  LStore: TStorage;
begin
  LStore := OpenBlockFile(ABlockFile, False);
  try
    LStore.DeleteBlockChainBlocks(AFromBlock);
    WriteLn(Format('%s now stores blocks %d..%d', [ABlockFile, LStore.FirstBlock, LStore.LastBlock]));
  finally
    LStore.Free;
  end;
end;

end.
