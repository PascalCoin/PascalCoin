program pasctool;

{ Copyright (c) 2026 by Herman Schoenfeld

  Distributed under the MIT software license, see the accompanying file LICENSE
  or visit http://www.opensource.org/licenses/mit-license.php.

  This unit is a part of the PascalCoin Project, an infinitely scalable
  cryptocurrency. Find us here:
  Web: https://www.pascalcoin.org
  Source: https://github.com/PascalCoin/PascalCoin

  THIS LICENSE HEADER MUST NOT BE REMOVED.

}

{ Command-line diagnostic and recovery utility for PascalCoin node data.
  Run it while the node or wallet that owns the Data folder is stopped.
  See pasctool/README.md for the commands. }

{$IFDEF FPC}
  {$mode delphi}
{$ENDIF}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  SysUtils, UOpenSSL, UCrypto, UConst,
  UPascToolCommon, UPascToolHelp, UPascToolInspect, UPascToolBlocks, UPascToolNode, UPascToolSettings;

function CommandSyntax(const AName: String): String;
var
  LInfo: TPascToolCommandInfo;
begin
  if FindCommand(AName, LInfo) then Result := LInfo.Syntax
  else Result := '';
end;

{ Handles pasctool, pasctool help [command] and pasctool <command> --help. }
function HandleHelp: Boolean;
var
  LInfo: TPascToolCommandInfo;
  LName: String;
begin
  Result := True;
  if (ParamCount = 0) or (ParamStr(1) = '--help') or (ParamStr(1) = '-h') or ((ParamStr(1) = 'help') and (ParamCount = 1)) then
    ShowUsage
  else if ParamStr(1) = 'help' then begin
    LName := ParamStr(2);
    if FindCommand(LName, LInfo) then ShowCommandHelp(LInfo)
    else begin
      WriteLn('Unknown command ', LName, '.');
      WriteLn;
      ShowUsage;
      ExitCode := 64;
    end;
  end else if (ParamCount >= 2) and ((ParamStr(2) = '--help') or (ParamStr(2) = '-h')) and FindCommand(ParamStr(1), LInfo) then
    ShowCommandHelp(LInfo)
  else Result := False;
end;

function Arg(AIndex: Integer): String;
begin
  Result := ParamStr(AIndex);
end;

function ArgBlock(AIndex: Integer): Int64;
begin
  if not TryStrToInt64(ParamStr(AIndex), Result) or (Result < 0) then
    raise EPascTool.Create('Not a block number: ' + ParamStr(AIndex));
end;

procedure RequireArgs(ACount: Integer);
begin
  if ParamCount <> ACount then
    raise EPascTool.Create('Wrong number of arguments. Usage: pasctool ' + ParamStr(1) + ' ' + CommandSyntax(ParamStr(1)) +
      '. Run pasctool help ' + ParamStr(1) + ' for details.');
end;

{ Commands that change a file take --write as their last argument. }
procedure RequireWriteFlag(AIndex: Integer);
begin
  if (ParamCount = AIndex - 1) or ((ParamCount = AIndex) and (Arg(AIndex) <> '--write')) then
    raise EPascTool.Create(ParamStr(1) + ' changes the file it names. Add --write to confirm.');
  RequireArgs(AIndex);
end;

function InfoFiles: TArray<String>;
var
  I: Integer;
begin
  Result := nil;
  if ParamCount < 2 then RequireArgs(2);
  SetLength(Result, ParamCount - 1);
  for I := 2 to ParamCount do Result[I - 2] := Arg(I);
end;

function RunCommand(const ACommand: String): Boolean;
begin
  Result := True;
  if ACommand = 'info' then
    ShowFileInfo(InfoFiles)
  else if ACommand = 'dump-blocks' then begin
    RequireArgs(5);
    DumpBlocks(Arg(2), ArgBlock(3), ArgBlock(4), Arg(5));
  end else if ACommand = 'dump-headers' then begin
    RequireArgs(5);
    DumpHeaders(Arg(2), ArgBlock(3), ArgBlock(4), Arg(5));
  end else if ACommand = 'export' then begin
    RequireArgs(5);
    ExportBlocks(Arg(2), ArgBlock(3), ArgBlock(4), Arg(5));
  end else if ACommand = 'verify' then begin
    RequireArgs(4);
    Result := VerifyBlocks(Arg(2), Arg(3), Arg(4), False);
  end else if ACommand = 'import' then begin
    RequireWriteFlag(5);
    Result := VerifyBlocks(Arg(2), Arg(3), Arg(4), True);
  end else if ACommand = 'replay' then begin
    RequireArgs(5);
    Result := ReplayBlocks(Arg(2), Arg(3), Arg(4), Arg(5));
  end else if ACommand = 'serve-check' then begin
    RequireArgs(3);
    Result := ServeCheckBlocks(Arg(2), Arg(3));
  end else if ACommand = 'truncate' then begin
    RequireWriteFlag(4);
    TruncateBlocks(Arg(2), ArgBlock(3));
  end else if ACommand = 'seed' then begin
    RequireArgs(5);
    RunSeedNode(Arg(2), Arg(3), Arg(4), Arg(5));
  end else if ACommand = 'settings' then begin
    RequireArgs(2);
    ShowAppParams(Arg(2));
  end else if ACommand = 'fixed-peers' then begin
    RequireWriteFlag(4);
    if Arg(3) = '--clear' then SetFixedPeers(Arg(2), '')
    else SetFixedPeers(Arg(2), Arg(3));
  end else
    raise EPascTool.Create('Unknown command ' + ACommand + '. Run pasctool help for the list of commands.');
end;

begin
  if HandleHelp then Exit;
  try
    if not LoadSSLCrypt then raise EPascTool.Create('Cannot load ' + SSL_C_LIB);
    TCrypto.InitCrypto;
    if not RunCommand(Arg(1)) then ExitCode := 1;
  except
    on E: Exception do begin
      WriteLn('ERROR ', E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
