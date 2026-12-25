# PascalCoin 5.9.7

This patch fixes a crash after a safebox checkpoint download and the progress shown
while a node restores its blocks. It also adds a block recovery utility.

## Changes

- A node that downloads a safebox checkpoint opens its block storage before saving the first block, instead of crashing ([#79](https://github.com/PascalCoin/PascalCoin/pull/79)).
- A restore that copies blocks from an older `BlockChainStream.blocks` file reports progress while it reads, and shows the real last block and percentage.
- The log says when saving blocks waits for the operation index, which could look like a hang.
- `pasctool` exports, verifies and imports block ranges between nodes and diagnoses block files. It is not in the packages below; build it from [src/pasctool](https://github.com/PascalCoin/PascalCoin/tree/5.9.7/src/pasctool).

Consensus rules and block validation are unchanged.

## macOS

Download `PascalCoin-5.9.7-macOS.dmg` and drag either wallet app to Applications.
Both wallets run natively on Apple silicon and Intel Macs.

The apps are not notarized by Apple. On macOS 15 and later, click Done on the
first-start warning, then open System Settings, Privacy & Security and click
Open Anyway. On macOS 14 and earlier, Control-click the app and choose Open.

## Applications

| Application | Executable | macOS app |
|---|---|---|
| Classic wallet | `PascalCoinWalletLazarus` | PascalCoin Wallet |
| Experimental wallet | `PascalCoinWalletExperimental` | PascalCoin Wallet Experimental |
| Daemon | `pascalcoin_daemon` | |
| Reference miner | `PascalCoinMiner` | |

Windows executables have the `.exe` suffix. Windows and Linux archives include
the OpenSSL 1.1 runtime, which must stay beside the executables. The macOS build
uses CryptoLib4Pascal and does not require OpenSSL. The macOS `.tar.gz` archive
keeps all four programs for command-line use. Its daemon and miner are Intel
builds, which Apple silicon runs through Rosetta. Linux wallets require the native GTK2
runtime libraries. On Linux, launch the executables from the extracted folder so
the bundled runtime can be found.

See [Build 5.9.7](https://github.com/PascalCoin/PascalCoin/blob/5.9.7/CHANGELOG.md#build-597)
for the complete change list.
