unit UPascToolCommon;

{ Copyright (c) 2026 by Herman Schoenfeld

  Distributed under the MIT software license, see the accompanying file LICENSE
  or visit http://www.opensource.org/licenses/mit-license.php.

  This unit is a part of the PascalCoin Project, an infinitely scalable
  cryptocurrency. Find us here:
  Web: https://www.pascalcoin.org
  Source: https://github.com/PascalCoin/PascalCoin

  THIS LICENSE HEADER MUST NOT BE REMOVED.

}

{ Shared helpers for pasctool commands: hex and checksum formatting, file
  copying, and opening the exact files a command names. pasctool never looks a
  file up from a folder, a setting or a previous run.

  Public types in this unit:
  | Type | Purpose |
  |---|---|
  | EPascTool | Error raised for invalid input or failed checks; pasctool prints its message and exits with 1. |
  | TPascToolLogEcho | Echoes node error log lines to the console while a command runs core code. |
}

{$IFDEF FPC}
  {$mode delphi}
{$ENDIF}

interface

uses
  Classes, SysUtils, UBaseTypes, UCrypto, ULog, UBlockChain, UPCAbstractMem, UFileStorage, UAbstractMemBlockchainStorage;

type
  EPascTool = class(Exception);

  TPascToolLogEcho = class
  public
    procedure OnLog(ALogType: TLogType; ATime: TDateTime; AThreadID: TThreadID; const ASender, ALogText: String);
  end;

const
  CT_PascTool_SafeboxExt = '.am_safebox';
  CT_PascTool_BlocksExt = '.am_blocks';
  CT_PascTool_LegacyBlocksExt = '.blocks';
  // File names a node expects inside <folder>/Data; used only for work folders pasctool creates.
  CT_PascTool_WorkSafeboxFile = 'safebox.am_safebox';
  CT_PascTool_WorkBlocksFile = 'BlockChainStream.am_blocks';

function ToHex(const ABytes: TRawBytes): String;
function ReadFileBytes(const AFileName: String): TBytes;
function BytesSha256Hex(const ABytes: TBytes): String;
function StreamSha256Hex(AStream: TMemoryStream): String;
procedure CopyFileContents(const ASource, ADest: String);
function JoinPath(const AFolder, AName: String): String;
procedure RequireFile(const AFileName, AExtension, AWhat: String);
function OpenHeaderFile(const AFileName: String): TPCAbstractMem;
function IsLegacyBlockFile(const AFileName: String): Boolean;
function OpenBlockFile(const AFileName: String; AReadOnly: Boolean): TStorage;
function CreateBlockFile(const AFileName: String): TAbstractMemBlockchainStorage;
function CreateWorkFolder(const AWorkDir: String): String;

implementation

procedure TPascToolLogEcho.OnLog(ALogType: TLogType; ATime: TDateTime; AThreadID: TThreadID; const ASender, ALogText: String);
begin
  if ALogType = lterror then WriteLn('  node error: ', ASender, ': ', ALogText);
end;

function ToHex(const ABytes: TRawBytes): String;
begin
  Result := TCrypto.ToHexaString(ABytes);
end;

function ReadFileBytes(const AFileName: String): TBytes;
var
  LStream: TFileStream;
begin
  Result := nil;
  LStream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, LStream.Size);
    if Length(Result) > 0 then LStream.ReadBuffer(Result[0], Length(Result));
  finally
    LStream.Free;
  end;
end;

function BytesSha256Hex(const ABytes: TBytes): String;
var
  LRaw: TRawBytes;
begin
  SetLength(LRaw, Length(ABytes));
  if Length(ABytes) > 0 then Move(ABytes[0], LRaw[0], Length(ABytes));
  Result := ToHex(TCrypto.DoSha256(LRaw));
end;

function StreamSha256Hex(AStream: TMemoryStream): String;
var
  LRaw: TRawBytes;
begin
  SetLength(LRaw, AStream.Size);
  if AStream.Size > 0 then Move(AStream.Memory^, LRaw[0], AStream.Size);
  Result := ToHex(TCrypto.DoSha256(LRaw));
end;

procedure CopyFileContents(const ASource, ADest: String);
var
  LIn, LOut: TFileStream;
begin
  LIn := TFileStream.Create(ASource, fmOpenRead or fmShareDenyWrite);
  try
    LOut := TFileStream.Create(ADest, fmCreate);
    try
      LOut.CopyFrom(LIn, LIn.Size);
    finally
      LOut.Free;
    end;
  finally
    LIn.Free;
  end;
end;

function JoinPath(const AFolder, AName: String): String;
begin
  Result := IncludeTrailingPathDelimiter(AFolder) + AName;
end;

procedure RequireFile(const AFileName, AExtension, AWhat: String);
begin
  if not SameText(ExtractFileExt(AFileName), AExtension) then
    raise EPascTool.CreateFmt('Expected %s (a %s file), got %s', [AWhat, AExtension, AFileName]);
  if not FileExists(AFileName) then raise EPascTool.Create('File not found: ' + AFileName);
end;

function OpenHeaderFile(const AFileName: String): TPCAbstractMem;
begin
  RequireFile(AFileName, CT_PascTool_SafeboxExt, 'a safebox or checkpoint');
  Result := TPCAbstractMem.Create(AFileName, True);
end;

function IsLegacyBlockFile(const AFileName: String): Boolean;
begin
  Result := SameText(ExtractFileExt(AFileName), CT_PascTool_LegacyBlocksExt);
end;

{ The format comes from the extension of the file the user named: .am_blocks is
  the 5.x store, .blocks the older contiguous store. }
function OpenBlockFile(const AFileName: String; AReadOnly: Boolean): TStorage;
var
  LAm: TAbstractMemBlockchainStorage;
begin
  if not (SameText(ExtractFileExt(AFileName), CT_PascTool_BlocksExt) or IsLegacyBlockFile(AFileName)) then
    raise EPascTool.CreateFmt('Expected a block file (%s or %s), got %s', [CT_PascTool_BlocksExt, CT_PascTool_LegacyBlocksExt, AFileName]);
  if not FileExists(AFileName) then raise EPascTool.Create('File not found: ' + AFileName);
  if IsLegacyBlockFile(AFileName) then Result := TFileStorage.Create(nil)
  else begin
    LAm := TAbstractMemBlockchainStorage.Create(nil);
    LAm.UseMultithread := False;
    Result := LAm;
  end;
  Result.ReadOnly := AReadOnly;
  Result.StorageFilename := AFileName;
  if not Result.Initialize then begin
    FreeAndNil(Result);
    raise EPascTool.Create('Cannot open block file ' + AFileName);
  end;
end;

function CreateBlockFile(const AFileName: String): TAbstractMemBlockchainStorage;
begin
  if FileExists(AFileName) then raise EPascTool.Create('File already exists: ' + AFileName);
  Result := TAbstractMemBlockchainStorage.Create(nil);
  Result.UseMultithread := False;
  Result.ReadOnly := False;
  Result.StorageFilename := AFileName;
  if not Result.Initialize then begin
    FreeAndNil(Result);
    raise EPascTool.Create('Cannot create block file ' + AFileName);
  end;
end;

function CreateWorkFolder(const AWorkDir: String): String;
begin
  if DirectoryExists(AWorkDir) then raise EPascTool.Create('The work folder must not exist yet: ' + AWorkDir);
  Result := JoinPath(ExcludeTrailingPathDelimiter(AWorkDir), 'Data');
  if not ForceDirectories(Result) then raise EPascTool.Create('Cannot create ' + Result);
end;

end.
