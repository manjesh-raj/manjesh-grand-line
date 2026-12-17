# Setup guide

Getting a local build of Grand Line running, from a clean checkout to an open app.

## Build

From the repo root:

```
cd native
./build_native_app.sh
```

This runs `swift build -c release` and assembles the result into a real, double-clickable
`.app` bundle. It also codesigns the bundle with a local dev identity when one exists on the
machine, which keeps saved SSH keys readable across rebuilds - see `native/README.md`'s "Local
signing setup" section if you haven't set that identity up yet, and for day-to-day `swift build`/
`swift run` development instructions.

## Launch

The build lands at `dist/Grand Line.app`, one level up from `native/`:

```
open "../dist/Grand Line.app"
```

(or just double-click it in Finder).

## App-lock password

The app is gated by a password lock screen shown before any content is visible. **There is no
default password, and this is intentional** - a fresh build/install always starts with no
`GRANDLINE_APP_PASSWORD` secret configured, rather than shipping with a default credential that
would be trivially discoverable and defeat the whole point of the lock.

Until that secret is set, the lock screen shows a message telling you to configure it and
relaunch - there's no form to fill in. To set the password for the first time, run:

```
av save GRANDLINE_APP_PASSWORD
```

in a terminal (Automic Vault will prompt you for the value directly, never through this app), or
use Automic Vault's own native app. This terminal command (or Automic Vault's own app) is the
only real path for that first bootstrap - the app's own Vault tab is **not** a valid option here,
even though it has a "+ Add Secret" flow that looks like it would work: the Vault tab lives inside
Grand Line's main UI, which sits behind this same lock screen, so it isn't reachable until you're
already unlocked.

Once that secret exists, relaunch the app and the real password form appears.

Once you're unlocked, the Vault tab's "+ Add Secret" flow becomes a real option again - use it to
update or rotate the password later, not for the very first setup.

If `av` itself isn't installed yet, the lock screen detects that too and offers an "Install
Automic Vault" button right there, which installs the same Homebrew cask the Updates/Vault pages
use - no terminal needed for that part, though you'll still need the terminal (or Automic Vault's
own app) to set the password itself afterward.

## Google sign-in for the app lock (optional)

Instead of the password above, the lock can ask for one Google account.
It is one switch with two modes, in **Settings › Security**.

- **Require Google sign-in to open Grand Line** off: the password lock above, exactly as described.
- On: the lock screen shows only **Continue with Google**.
  The Automic Vault password, the Touch ID fallback and the menu-bar popover's password field stop opening the app.
  Turning the switch off brings the password lock straight back.

Nothing from a sign-in is kept between launches, so Google is asked on every launch, after the idle time and after a full session.
An offline Mac stays locked until it is back online.

### Setting it up

1. In Google Cloud Console, create an OAuth client of type **Desktop app** with the `openid` and `email` scopes.
   No redirect URI is needed: Grand Line listens on a random `127.0.0.1` port for each sign-in.
2. In Settings › Security, paste the **Google client ID**, then the **Client secret**.
   The secret goes to the Keychain and is never shown again.
3. Press **Pin with Google…**.
   The lighthouse appears; sign in with the account you want, then press **Pin this account**.
   Pinning turns the switch on.

Until an account is pinned, the switch is inert and the password lock is the one in force.
**Change…** on the Pinned account row repeats step 3, and backing out keeps the old pin.

### If sign-in breaks

The client can be replaced from the lock screen, but the pinned account must still sign in.
If Google refuses the client, the lock screen offers **Paste the Google client again**.
If the secret is missing from the Keychain, the lock screen asks for it directly.
A pasted client is saved only once the pinned account signs in with it.

If you cannot sign in at all, turn Google sign-in off from a terminal and relaunch:

```
defaults write com.manjesh.grandline.native fm.appLockGoogleEnabled -bool false
```

The app then uses the password lock again, or opens with no lock if the password lock was off.
The Automic Vault secret is still what the password lock checks, so keep it.
