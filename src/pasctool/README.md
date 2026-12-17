# pasctool

`pasctool` is a command-line utility for diagnosing and repairing PascalCoin node
data. It inspects safebox, checkpoint and block files, moves full blocks between
nodes, checks that a block file can serve them and replays them with full
validation.

Every command names the exact files it reads or writes. `pasctool` never looks a
file up in a folder, reads no settings and keeps no state between runs. Commands
that change a file take `--write` as their last argument. Outputs (packages,
dumps and work folders) must not exist yet.

Stop the node or wallet that uses a file before running a command on it. Back up
a file before a command changes it.

## Build

From the repository root, with Lazarus and FPC installed:

```sh
lazbuild -B src/pasctool.lpi
```

This writes `src/pasctool` (`src/pasctool.exe` on Windows). On Windows and Linux,
place OpenSSL 1.1 from `windows-dll` or `linux-libs` beside the program, as for
the daemon. Linux systems that already run the daemon have it installed.

## Commands

A node keeps its files in its Data folder, such as `%APPDATA%\PascalCoin\Data`
on Windows or `~/PascalCoin/Data` on Linux:

| File | Holds |
|---|---|
| `safebox.am_safebox` | Account state and the header of every block. |
| `checkpoint*.am_safebox` | Earlier copies of the safebox. |
| `BlockChainStream.am_blocks` | Full blocks, in the 5.x store a running node reads first. |
| `BlockChainStream.blocks` | Full blocks, in the older store. |

Run `pasctool help` for the list of commands, and `pasctool help <command>` or
`pasctool <command> --help` for a command's arguments, checks and an example.
`<blockFile>` is a `.am_blocks` or `.blocks` file, and the extension selects the
format.

| Command | Writes | Purpose |
|---|---|---|
| `info <file> [<file>...]` | No | Shows what each safebox, checkpoint or block file holds. |
| `dump-blocks <blockFile> <from> <to> <newOutDir>` | New folder | Writes `blocks.tsv`, `operations.tsv` and one raw file per stored block. |
| `dump-headers <file.am_safebox> <from> <to> <newOut.tsv>` | New file | Writes the block headers a safebox or checkpoint holds, with accumulated work. |
| `export <blockFile> <from> <to> <newPackageDir>` | New folder | Writes a block package for the range. |
| `verify <headers.am_safebox> <blocks.am_blocks> <packageDir>` | No | Checks a package against a header file and a block file. |
| `import <headers.am_safebox> <blocks.am_blocks> <packageDir> --write` | The block file | Verifies a package, then stores the blocks the block file lacks. |
| `replay <checkpoint.am_safebox> <headers.am_safebox> <packageDir> <newWorkDir>` | New folder | Re-executes a package from a checkpoint and checks the account states. |
| `serve-check <blockFile> <packageDir>` | No | Checks a node reading the block file would serve each package block. |
| `truncate <blockFile> <fromBlock> --write` | The block file | Deletes the blocks of a block file from a height upwards. |
| `seed <safebox.am_safebox> <blocks.am_blocks> <newWorkDir> <peerIp:4004>` | New folder | Runs an isolated node on copies of the files that connects only to the given peer. |
| `settings <AppParams.prm>` | No | Lists the saved settings in a classic wallet settings file. |
| `fixed-peers <AppParams.prm> <ip:4004[;ip:4004]>\|--clear --write` | The settings file | Sets or clears the fixed peer list. |

`serve-check` reads each block from the block file and encodes it exactly as
the network handler for `GET_BLOCKS` does. `replay` and `seed` run node code,
which opens files by its own names, so they copy the files named into a new work
folder and run there. The files named are only read.

## Block packages

A node that started from a checkpoint holds headers, but not full blocks, for
the heights below its first stored block. When another node asks it for one of
those blocks it answers "Operations of block ... not found". A block package
lets a node that has the full blocks give them to one that has only the
headers.

A package is a folder with `manifest.tsv` and one file per block in the network
encoding. The manifest lists each block's file, its SHA-256, proof of work,
operations hash and starting account-state hash.

The receiver does not have to trust the sender. For every block, `verify` and
`import` check that:

1. the file matches its manifest checksum and decodes as the expected block;
2. the block header equals the header the named safebox holds for that height;
3. the block's operations hash to that header's operations hash.

`import` writes nothing unless every block passes, and it skips blocks the block
file already stores. It writes only to the `.am_blocks` file named, which a
running node reads first. No other file changes.

`replay` goes further. It copies a checkpoint into a new work folder, then
re-executes the package's blocks from that checkpoint with the node's normal
validation. Each block's starting account state must match its header, and the
replayed headers must equal the named safebox's. When that safebox also holds
the next header, the final account state is checked against it too. Only the new
work folder is written.

### Moving blocks to another node

On the node that has the blocks:

```bat
pasctool export %APPDATA%\PascalCoin\Data\BlockChainStream.am_blocks 1137833 1138524 blocks-1137833
```

On the receiving node, with the node stopped and `BlockChainStream.am_blocks`
backed up:

```bat
set D=%APPDATA%\PascalCoin\Data
pasctool verify %D%\safebox.am_safebox %D%\BlockChainStream.am_blocks blocks-1137833
pasctool import %D%\safebox.am_safebox %D%\BlockChainStream.am_blocks blocks-1137833 --write
pasctool serve-check %D%\BlockChainStream.am_blocks blocks-1137833
```

To re-execute the blocks as well, export from a height at or below a checkpoint
the receiver holds, and replay from that checkpoint:

```bat
pasctool replay %D%\checkpoint8.am_safebox %D%\safebox.am_safebox blocks-1137800 replay-work
```

After an import the block file may have a gap. It serves the imported
heights and still answers "not found" inside the gap. Importing lowers the
node's first stored block, and the node uses that height to choose how to follow
a competing chain with more work. For a fork above it, the node tries to
reorganize from stored blocks instead of downloading a checkpoint. That path
has not been tested with a gap in the stored blocks.
