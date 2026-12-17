unit UPascToolHelp;

{ Copyright (c) 2026 by Herman Schoenfeld

  Distributed under the MIT software license, see the accompanying file LICENSE
  or visit http://www.opensource.org/licenses/mit-license.php.

  This unit is a part of the PascalCoin Project, an infinitely scalable
  cryptocurrency. Find us here:
  Web: https://www.pascalcoin.org
  Source: https://github.com/PascalCoin/PascalCoin

  THIS LICENSE HEADER MUST NOT BE REMOVED.

}

{ Help text for pasctool: the command overview and one page per command.

  Public types in this unit:
  | Type | Purpose |
  |---|---|
  | TPascToolCommandInfo | One command's name, group, syntax and one-line summary. |
}

{$IFDEF FPC}
  {$mode delphi}
{$ENDIF}

interface

type
  TPascToolCommandInfo = record
    Name: String;
    Group: String;
    Syntax: String;
    Summary: String;
  end;

const
  CT_PascToolCommands: array[0..11] of TPascToolCommandInfo = (
    (Name: 'info'; Group: 'Inspect (read-only)'; Syntax: '<file> [<file>...]';
     Summary: 'What each named safebox, checkpoint or block file holds'),
    (Name: 'dump-blocks'; Group: 'Inspect (read-only)'; Syntax: '<blockFile> <from> <to> <newOutDir>';
     Summary: 'Blocks and operations of a block file as TSV, plus raw block files'),
    (Name: 'dump-headers'; Group: 'Inspect (read-only)'; Syntax: '<file.am_safebox> <from> <to> <newOut.tsv>';
     Summary: 'Block headers held by a safebox or checkpoint, as TSV'),
    (Name: 'export'; Group: 'Block packages'; Syntax: '<blockFile> <from> <to> <newPackageDir>';
     Summary: 'Write a block package for a range of a block file'),
    (Name: 'verify'; Group: 'Block packages'; Syntax: '<headers.am_safebox> <blocks.am_blocks> <packageDir>';
     Summary: 'Check a package against a header file and a block file'),
    (Name: 'import'; Group: 'Block packages'; Syntax: '<headers.am_safebox> <blocks.am_blocks> <packageDir> --write';
     Summary: 'Verify a package, then store the blocks the block file lacks'),
    (Name: 'replay'; Group: 'Block packages'; Syntax: '<checkpoint.am_safebox> <headers.am_safebox> <packageDir> <newWorkDir>';
     Summary: 'Re-execute a package from a checkpoint and check account states'),
    (Name: 'serve-check'; Group: 'Block packages'; Syntax: '<blockFile> <packageDir>';
     Summary: 'Check a node reading the block file would serve every package block'),
    (Name: 'truncate'; Group: 'Block packages'; Syntax: '<blockFile> <fromBlock> --write';
     Summary: 'Delete the blocks of a block file from a height upwards'),
    (Name: 'seed'; Group: 'Network'; Syntax: '<safebox.am_safebox> <blocks.am_blocks> <newWorkDir> <peerIp:4004>';
     Summary: 'Run an isolated node on copies of the files, serving one peer'),
    (Name: 'settings'; Group: 'Wallet settings (wallet closed)'; Syntax: '<AppParams.prm>';
     Summary: 'List the saved settings in a classic wallet settings file'),
    (Name: 'fixed-peers'; Group: 'Wallet settings (wallet closed)'; Syntax: '<AppParams.prm> <ip:4004[;ip:4004...]>|--clear --write';
     Summary: 'Set or clear the fixed peer list in a wallet settings file')
  );

function FindCommand(const AName: String; var AInfo: TPascToolCommandInfo): Boolean;
procedure ShowUsage;
procedure ShowCommandHelp(const AInfo: TPascToolCommandInfo);

implementation

uses
  SysUtils, UConst;

function FindCommand(const AName: String; var AInfo: TPascToolCommandInfo): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := Low(CT_PascToolCommands) to High(CT_PascToolCommands) do
    if CT_PascToolCommands[I].Name = AName then begin
      AInfo := CT_PascToolCommands[I];
      Result := True;
      Exit;
    end;
end;

procedure ShowUsage;
var
  I: Integer;
  LGroup: String;
begin
  WriteLn('pasctool ', CT_ClientAppVersion, ': PascalCoin diagnostic and recovery utility');
  WriteLn;
  WriteLn('Usage: pasctool <command> <arguments>');
  WriteLn('       pasctool help <command>     (or pasctool <command> --help)');
  LGroup := '';
  for I := Low(CT_PascToolCommands) to High(CT_PascToolCommands) do begin
    if CT_PascToolCommands[I].Group <> LGroup then begin
      LGroup := CT_PascToolCommands[I].Group;
      WriteLn;
      WriteLn(LGroup, ':');
    end;
    WriteLn(Format('  %-13s %s', [CT_PascToolCommands[I].Name, CT_PascToolCommands[I].Summary]));
  end;
  WriteLn;
  WriteLn('Every command names the exact files it reads or writes. pasctool finds no file');
  WriteLn('itself and reads no settings. A node keeps its files in its Data folder, for example');
  WriteLn('%APPDATA%\PascalCoin\Data or ~/PascalCoin/Data:');
  WriteLn('  safebox.am_safebox, checkpoint*.am_safebox   headers and account state');
  WriteLn('  BlockChainStream.am_blocks                    blocks (5.x store)');
  WriteLn('  BlockChainStream.blocks                       blocks (older store)');
  WriteLn('Stop the node or wallet that uses a file first, and back it up before a --write command.');
end;

procedure Line(const S: String);
begin
  if S = '' then WriteLn
  else WriteLn('  ', S);
end;

procedure ShowCommandDetails(const AName: String);
begin
  if AName = 'info' then begin
    Line('For each .am_safebox file, the blocks it holds headers for, the last proof of');
    Line('work and the aggregated hashrate. For each .am_blocks or .blocks file, the');
    Line('range of blocks it stores. A stored range can have gaps. Opens files read-only.');
    Line('');
    Line('Example: pasctool info D:\Data\safebox.am_safebox D:\Data\BlockChainStream.am_blocks');
  end else if AName = 'dump-blocks' then begin
    Line('Writes blocks.tsv (one header row per block with its operation count),');
    Line('operations.tsv (one row per operation with its hash and description) and');
    Line('raw/block_<n>.bin for each stored block in the range. Missing blocks appear as');
    Line('"missing" rows. The block file is opened read-only and the output folder must');
    Line('not exist yet. Dump two block files and compare them to find where they differ.');
    Line('');
    Line('Example: pasctool dump-blocks D:\Data\BlockChainStream.am_blocks 1137800 1137900 dump');
  end else if AName = 'dump-headers' then begin
    Line('Writes the block headers a safebox or checkpoint file holds, with each');
    Line('block''s accumulated work. A node that started from a checkpoint has these');
    Line('headers even where it has no full blocks. The file is opened read-only and the');
    Line('output file must not exist yet.');
    Line('');
    Line('Example: pasctool dump-headers D:\Data\safebox.am_safebox 1137800 1137900 headers.tsv');
  end else if AName = 'export' then begin
    Line('Writes a block package: manifest.tsv and blocks/<n>.blk in the network');
    Line('encoding. Each block is reloaded and its operations hashed before it is');
    Line('written, so a damaged file is caught here. Every block in the range must be');
    Line('stored in the block file. The block file is opened read-only and the package');
    Line('folder must not exist yet.');
    Line('');
    Line('Example: pasctool export D:\Data\BlockChainStream.am_blocks 1137833 1138524 blocks-1137833');
  end else if AName = 'verify' then begin
    Line('Checks every package block against the two files named. The block file must');
    Line('match its manifest checksum and decode as the right block, its header must');
    Line('equal the header the header file holds for that height, and its operations');
    Line('must hash to that header''s operations hash. Reports which blocks the block');
    Line('file lacks and which it already stores. Opens both files read-only.');
    Line('');
    Line('Example: pasctool verify D:\Data\safebox.am_safebox D:\Data\BlockChainStream.am_blocks blocks-1137833');
  end else if AName = 'import' then begin
    Line('Runs every verify check, and only when all blocks pass stores the ones the');
    Line('block file lacks, then reads them back. Blocks it already stores are left as');
    Line('they are. Writes only to the .am_blocks file named. The header file is read');
    Line('only. Stop the node and back up the block file first.');
    Line('');
    Line('Example: pasctool import D:\Data\safebox.am_safebox D:\Data\BlockChainStream.am_blocks blocks-1137833 --write');
  end else if AName = 'replay' then begin
    Line('Creates <newWorkDir>, copies the checkpoint into it, stores the package blocks');
    Line('from the checkpoint''s height onwards there, and loads that folder as a node,');
    Line('which re-executes them with full validation. Each block''s starting account');
    Line('state must match its header, the replayed headers must equal the header file,');
    Line('and when the header file holds the next header the final account state must');
    Line('match it too. The package must contain the checkpoint''s next block. Only the');
    Line('new work folder is written.');
    Line('');
    Line('Example: pasctool replay D:\Data\checkpoint8.am_safebox D:\Data\safebox.am_safebox blocks-1137800 replay-work');
  end else if AName = 'serve-check' then begin
    Line('For each package block, reads the block file and encodes the block exactly as');
    Line('the network handler for GET_BLOCKS does, and compares the bytes with the');
    Line('package. Use it after import to confirm a node would serve the range, or');
    Line('before to see which blocks it would answer "not found" for. Read-only.');
    Line('');
    Line('Example: pasctool serve-check D:\Data\BlockChainStream.am_blocks blocks-1137833');
  end else if AName = 'truncate' then begin
    Line('Deletes every block at and above <fromBlock> from the block file named. No');
    Line('other file is changed. Use it to remove damaged blocks or to build a test');
    Line('copy. Back up the block file first.');
    Line('');
    Line('Example: pasctool truncate D:\Data\BlockChainStream.am_blocks 1139300 --write');
  end else if AName = 'seed' then begin
    Line('Creates <newWorkDir>, copies the safebox and block file into it, and loads it');
    Line('as a node with no listening server, no peer discovery and no checkpoint');
    Line('downloads. It connects out to the one peer given, which then syncs from it like');
    Line('from any node. The files named are only read. Press Enter to stop.');
    Line('');
    Line('Example: pasctool seed D:\Data\safebox.am_safebox D:\Data\BlockChainStream.am_blocks seed-work 192.0.2.10:4004');
  end else if AName = 'settings' then begin
    Line('Lists every saved setting in a classic wallet''s AppParams.prm. The wallet');
    Line('keeps the file open while it runs, so close it first.');
    Line('');
    Line('Example: pasctool settings "%APPDATA%\PascalCoin\AppParams.prm"');
  end else if AName = 'fixed-peers' then begin
    Line('Sets the fixed peer list and remembered peers in the settings file named, as');
    Line('the wallet''s Available Node List dialog does, so the wallet connects only to');
    Line('those peers. --clear empties the fixed list so the wallet discovers peers');
    Line('normally again. Close the wallet first. The change applies at its next start.');
    Line('');
    Line('Example: pasctool fixed-peers "%APPDATA%\PascalCoin\AppParams.prm" 192.0.2.10:4004 --write');
  end;
end;

procedure ShowCommandHelp(const AInfo: TPascToolCommandInfo);
begin
  WriteLn('pasctool ', AInfo.Name, ' ', AInfo.Syntax);
  WriteLn;
  WriteLn('  ', AInfo.Summary, '.');
  WriteLn;
  ShowCommandDetails(AInfo.Name);
end;

end.
