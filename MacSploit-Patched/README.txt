MacSploit patched installer (Intel client, "751.2", keyless) - for Mac
=======================================================================

What this is
------------
macsploit.dylib is the MacSploit Intel client for Roblox 0.751.0.7511608
(Intel x86_64 Roblox.app; on Apple Silicon it runs under Rosetta), patched
so that:

  * it reports version 751.2 (instead of 751.1) and the
    "Version Error - MacSploit is out of date" dialog is bypassed
  * the license flags are forced on (Super User / keyless), so it stays
    unlocked even after the free trial runs out

How to install (easy)
---------------------
  1. Unzip this folder (double-click the zip) somewhere writable, e.g.
     Downloads or your Home folder. Do NOT run it from inside the zip or
     from a read-only disk.
  2. Double-click Install.command. If macOS blocks it: right-click > Open,
     or open Terminal in this folder and run:  bash Install.command
     (add "sudo" in front if it says permission denied)
     This is the moment the copy permanently locks itself to this Mac
     (see "One-Mac license" below).
  3. Wait for it to finish (first time downloads Roblox ~158 MB and
     MacSploit.app ~17 MB; needs internet. Usually 1-3 minutes).
  4. Open Macsploit from Applications / Launchpad.
     Roblox starts with the patched MacSploit client already loaded.

That's it. The installer works whether you already had MacSploit or not:
it installs MacSploit.app and the matching Intel Roblox if missing,
replaces a different Roblox version, adds the dylib load command, copies
the patched dylib in, and saves MacSploit's version info so opening
MacSploit will not auto-update over the patched dylib.

One-Mac license (IMPORTANT - self-destructing)
----------------------------------------------
This copy works on ONE Mac only: the first Mac that runs Install.command.

On that first run the copy permanently changes itself:
  * machine-specific data is appended to the end of macsploit.dylib in
    this folder (you will see "MSCPSEAL1:..." and "MSCPLOCK1:..." there),
  * a matching token is written into Install.command itself.
There is no separate license file to delete, and undoing just one of the
two does not unlock the copy.

  * Same Mac later (re-running Install.command, reinstalling Roblox):
    fine - it recognises the lock and keeps working.
  * ANY OTHER Mac (you pass / sell / zip this folder to someone else, or
    move it to another Mac): when its Install.command runs, the lock does
    not match, so THE COPY DELETES ITSELF - macsploit.dylib, Install.command
    and README.txt are removed (and the folder too if it is then empty) -
    and stops. It cannot be installed or used on that Mac.
  * TAMPERING / REVERSE-ENGINEERING: if anybody edits, resets, removes or
    swaps anything to undo the lock - changing the LICENSE_TOKEN line in
    Install.command, hex-editing or truncating macsploit.dylib, replacing
    one file with one from another copy, putting back a pristine dylib /
    script, deleting the appended bytes - the copy notices the mismatch
    and DELETES ITSELF too on the next run (same result: dead copy).
    (Just looking at the files, e.g. with strings/otool, is harmless;
    the copy only dies if something was changed.)
  * Do not edit Install.command or macsploit.dylib by hand, and keep the
    folder together. Copying just macsploit.dylib to another Mac is not
    covered by the license.
  * Want to move YOUR license to a new Mac? Ask the seller.

Requirements / good to know
---------------------------
  * A Mac (Apple Silicon recommended; Rosetta 2 is installed automatically
    if missing). On an Intel Mac, Roblox + the patched dylib work, but the
    MacSploit.app window itself is Apple Silicon only.
  * Internet connection for the first install.
  * It still needs MacSploit's whitelist server to be up to start (same
    as normal MacSploit).
  * The patched dylib only matches Roblox 0.751.0.7511608 (Intel). The
    installer pins that build and disables Roblox's self-updater.
  * First launch of Roblox may ask to allow Downloads / Documents folder
    access and the roblox.com keychain entry - click Allow.
  * If Roblox or Macsploit are open while installing, quit them (Cmd+Q)
    and open Macsploit again afterwards.
  * If MacSploit ever updates itself later and "out of date" comes back,
    just run Install.command again (it keeps your old dylib as
    ~/macsploit.dylib.backup-<date> and replaces any older Roblox).
  * Your old dylib is backed up as ~/macsploit.dylib.backup-<date>.

Checksums (sha256):
  patched macsploit.dylib payload (before the machine token is appended):
    d4c94602241c2b3f6efcc8bc4bbf1b10ccd3b293f94d0a56f54e20bab9e36a42
