unit UPascToolSettings;

{ Copyright (c) 2026 by Herman Schoenfeld

  Distributed under the MIT software license, see the accompanying file LICENSE
  or visit http://www.opensource.org/licenses/mit-license.php.

  This unit is a part of the PascalCoin Project, an infinitely scalable
  cryptocurrency. Find us here:
  Web: https://www.pascalcoin.org
  Source: https://github.com/PascalCoin/PascalCoin

  THIS LICENSE HEADER MUST NOT BE REMOVED.

}

{ Reads and changes the classic wallet's AppParams.prm while the wallet is
  closed: listing its settings and setting or clearing the fixed peer list, the
  same two values the Available Node List dialog writes. }

{$IFDEF FPC}
  {$mode delphi}
{$ENDIF}

interface

procedure ShowAppParams(const AFileName: String);
procedure SetFixedPeers(const AFileName, APeers: String);

implementation

uses
  SysUtils, UAppParams, UPascToolCommon;

const
  CT_PeerCache = 'PeerCache';
  CT_FixedServers = 'TryToConnectOnlyWithFixedServers';

function OpenAppParams(const AFileName: String): TAppParams;
begin
  if not FileExists(AFileName) then raise EPascTool.Create('Settings file not found: ' + AFileName);
  Result := TAppParams.Create(nil);
  try
    Result.FileName := AFileName;
  except
    Result.Free;
    raise EPascTool.Create('Cannot open ' + AFileName + '. Close the wallet first.');
  end;
end;

procedure ShowAppParams(const AFileName: String);
var
  LParams: TAppParams;
  I: Integer;
begin
  LParams := OpenAppParams(AFileName);
  try
    for I := 0 to LParams.Count - 1 do
      WriteLn(LParams.Param(I).ParamName, '=', LParams.Param(I).GetAsString(''));
  finally
    LParams.Free;
  end;
end;

{ An empty APeers clears the fixed list, so the wallet discovers peers normally. }
procedure SetFixedPeers(const AFileName, APeers: String);
var
  LParams: TAppParams;
begin
  LParams := OpenAppParams(AFileName);
  try
    WriteLn('Before: ', CT_FixedServers, '=', LParams.ParamByName[CT_FixedServers].GetAsString(''),
      ' ', CT_PeerCache, '=', LParams.ParamByName[CT_PeerCache].GetAsString(''));
    LParams.ParamByName[CT_FixedServers].SetAsString(APeers);
    if APeers <> '' then LParams.ParamByName[CT_PeerCache].SetAsString(APeers);
  finally
    LParams.Free;
  end;
  LParams := OpenAppParams(AFileName);
  try
    WriteLn('After:  ', CT_FixedServers, '=', LParams.ParamByName[CT_FixedServers].GetAsString(''),
      ' ', CT_PeerCache, '=', LParams.ParamByName[CT_PeerCache].GetAsString(''));
  finally
    LParams.Free;
  end;
end;

end.
