unit UPascToolNode;

{ Copyright (c) 2026 by Herman Schoenfeld

  Distributed under the MIT software license, see the accompanying file LICENSE
  or visit http://www.opensource.org/licenses/mit-license.php.

  This unit is a part of the PascalCoin Project, an infinitely scalable
  cryptocurrency. Find us here:
  Web: https://www.pascalcoin.org
  Source: https://github.com/PascalCoin/PascalCoin

  THIS LICENSE HEADER MUST NOT BE REMOVED.

}

{ Runs node code in isolation, in a work folder pasctool creates and fills from
  the files the user names: loading it as the daemon does, without listening,
  discovering peers or downloading checkpoints. Also the pasctool seed command,
  which serves such a work folder to one chosen peer.

  Public types in this unit:
  | Type | Purpose |
  |---|---|
  | TPascToolIsolatedNode | Owns a log and a loaded node on one work folder, with networking off unless a caller names a peer. |
}

{$IFDEF FPC}
  {$mode delphi}
{$ENDIF}

interface

uses
  Classes, SysUtils, UNode, UNetProtocol, UBlockChain, ULog, UPascToolCommon;

type
  TPascToolIsolatedNode = class
  private
    FLog: TLog;
    FEcho: TPascToolLogEcho;
    FNode: TNode;
  public
    constructor Create(const ANodeFolder, ALogName: String; AStorageClass: TStorageClass; const AFixedPeer: String);
    destructor Destroy; override;
    property Node: TNode read FNode;
  end;

procedure RunSeedNode(const ASafeboxFile, ABlockFile, AWorkDir, APeer: String);

implementation

uses
  UAbstractMemBlockchainStorage;

constructor TPascToolIsolatedNode.Create(const ANodeFolder, ALogName: String; AStorageClass: TStorageClass; const AFixedPeer: String);
var
  LServers: TNodeServerAddressArray;
begin
  inherited Create;
  FEcho := TPascToolLogEcho.Create;
  FLog := TLog.Create(nil);
  FLog.SaveTypes := CT_TLogTypes_ALL;
  FLog.FileName := IncludeTrailingPathDelimiter(ANodeFolder) + ALogName;
  FLog.OnInThreadNewLog := FEcho.OnLog;
  TNode.SetPascalCoinDataFolder(ExcludeTrailingPathDelimiter(ANodeFolder));
  // Fixed servers and the checkpoint setting must be in place before the node starts.
  if AFixedPeer <> '' then begin
    TNode.DecodeIpStringToNodeServerAddressArray(AFixedPeer, LServers);
    if Length(LServers) <> 1 then raise EPascTool.Create('Give exactly one peer as ip:4004');
    TNetData.NetData.DiscoverFixedServersOnly(LServers);
  end else
    TNetData.NetData.NetConnectionsActive := False;
  TNetData.NetData.MinFutureBlocksToDownloadNewSafebox := 0;
  FNode := TNode.Node;
  FNode.Bank.StorageClass := AStorageClass;
  FNode.InitSafeboxAndOperations($FFFFFFFF, nil);
end;

destructor TPascToolIsolatedNode.Destroy;
begin
  TNetData.NetData.NetConnectionsActive := False;
  TNetData.NetData.Free;
  FreeAndNil(FNode);
  FreeAndNil(FLog);
  FreeAndNil(FEcho);
  inherited;
end;

type
  TEnterKeyWaiter = class(TThread)
  protected
    procedure Execute; override;
  end;

procedure TEnterKeyWaiter.Execute;
begin
  ReadLn;
end;

procedure RunSeedNode(const ASafeboxFile, ABlockFile, AWorkDir, APeer: String);
var
  LWorkData: String;
  LNode: TPascToolIsolatedNode;
  LWaiter: TEnterKeyWaiter;
  LLastBlocks: Int64;
begin
  RequireFile(ASafeboxFile, CT_PascTool_SafeboxExt, 'a safebox');
  RequireFile(ABlockFile, CT_PascTool_BlocksExt, 'a block file');
  LWorkData := CreateWorkFolder(AWorkDir);
  // Node code opens files by its own names inside <folder>/Data and writes to them,
  // so it runs on copies in a new work folder, never on the files named.
  WriteLn('Copying ', ASafeboxFile, ' and ', ABlockFile, ' into ', LWorkData);
  CopyFileContents(ASafeboxFile, JoinPath(LWorkData, CT_PascTool_WorkSafeboxFile));
  CopyFileContents(ABlockFile, JoinPath(LWorkData, CT_PascTool_WorkBlocksFile));
  LNode := TPascToolIsolatedNode.Create(ExcludeTrailingPathDelimiter(AWorkDir), 'pasctool-seed.log', TAbstractMemBlockchainStorage, APeer);
  try
    WriteLn(Format('Loaded %d blocks (last %d), stored blocks %d..%d',
      [LNode.Node.Bank.BlocksCount, LNode.Node.Bank.BlocksCount - 1,
       LNode.Node.Bank.Storage.FirstBlock, LNode.Node.Bank.Storage.LastBlock]));
    // No listening server and no discovery: the only connection is the outgoing one to the peer.
    WriteLn('Serving to ', APeer, ' only. Press Enter to stop.');
    LLastBlocks := LNode.Node.Bank.BlocksCount;
    LWaiter := TEnterKeyWaiter.Create(False);
    try
      repeat
        Sleep(1000);
        CheckSynchronize(0);
        if LNode.Node.Bank.BlocksCount <> LLastBlocks then begin
          WriteLn(Format('Block count changed: %d -> %d', [LLastBlocks, LNode.Node.Bank.BlocksCount]));
          LLastBlocks := LNode.Node.Bank.BlocksCount;
        end;
      until LWaiter.Finished;
    finally
      LWaiter.Free;
    end;
    WriteLn('Stopping');
  finally
    LNode.Free;
  end;
  WriteLn('Stopped');
end;

end.
