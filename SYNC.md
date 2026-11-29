# Sync with Google Drive

Docboard keeps the board the same on your iPad and Mac by syncing it through your Google Drive. It's free and uses your own Drive storage.

- Docboard creates a **Docboard** folder in *My Drive*. It asks only for the `drive.file` permission, so it can see the files it made and nothing else in your Drive.
- Changes sync a few seconds after you make them. Each app also checks for changes every 20 seconds while it's open, when you switch back to it, and (on iPad) as you leave the app.
- **Conflicts are merged field by field.** If you change a shot's description on the iPad and its status on the Mac, both changes stay. If you change the *same* field on both devices before they sync, the newer change wins. Shots added on both devices are both kept.
- iPad sketches stay editable PencilKit strokes on the iPad. The Mac gets a picture of the ink, and if you redraw that sketch on the Mac, the iPad gets the Mac's version as an image layer. This works the same way as backups.

## One-time setup: your own Google sign-in keys (about 10 minutes)

Google only lets an app open the Drive sign-in page if it has its own keys. They're free. You make them once and use them in both apps.

1. Open **[console.cloud.google.com](https://console.cloud.google.com)** and sign in with the Google account that has your 5 TB of storage.
2. **Create a project.** Use the project picker at the top, then *New project*, and name it `Docboard`.
3. **Turn on the Drive API.** Go to *APIs & Services › Library*, search for **Google Drive API**, and click **Enable**.
4. **Set up the sign-in screen.** Go to *APIs & Services › OAuth consent screen* (it may be called *Google Auth Platform*) and click **Get started**.
   - App name: `Docboard`. Support email: your email.
   - Audience: **External**.
   - Contact email: your email. Agree, then click **Create**.
5. **Add the Drive permission.** Under *Data access*, click **Add or remove scopes**. Tick `.../auth/drive.file` (search for "drive.file"), then **Update** and **Save**.
6. **Publish it.** Under *Audience*, click **Publish app** and confirm *In production*.
   - Skip this and Google signs you out of Docboard every 7 days.
   - `drive.file` is a non-sensitive permission, so this shouldn't need Google to review anything.
7. **Make the iPad key.** Go to *Clients* (or *Credentials › Create credentials › OAuth client ID*).
   - Application type: **iOS**. Name: `Docboard iPad`. Bundle ID: `com.docboard.ipad`.
   - Click **Create**, then copy the **Client ID**. It ends in `.apps.googleusercontent.com`.
8. **Make the Mac key.** Create another client.
   - Application type: **Desktop app**. Name: `Docboard Mac`.
   - Copy both the **Client ID** and the **Client secret**.

Both keys must be in the **same** project. That's how the iPad can read the files the Mac made, and the Mac the iPad's.

### Put the keys in the apps

**iPad.** Copy `ipad/Config/Secrets.example.xcconfig` to `ipad/Config/Secrets.xcconfig`. Fill in your Apple team id and the iOS client id, then build and run from Xcode as usual:

```
DEVELOPMENT_TEAM = ABCDE12345
GOOGLE_IOS_CLIENT_ID = 1234567890-abc123.apps.googleusercontent.com
```

**Mac.** Create `mac/google-oauth.json`, then rebuild (`npm run dist`):

```json
{ "clientId": "1234567890-def456.apps.googleusercontent.com", "clientSecret": "GOCSPX-…" }
```

Git ignores both files, so the keys never end up on GitHub. Google treats the client secret of a desktop app as not truly secret, but keeping it out of a public repo is still good practice.

## Turning it on

1. On the device whose board you want to keep, open **⋯ › Sync with Google Drive…** and click **Sign in with Google**. Your browser (Mac) or a sign-in sheet (iPad) opens. Choose your account and allow access.
2. Do the same on the other device. It will say **Google Drive already has a board** and ask which one to keep:
   - **Use Drive's board** (the usual choice). This device switches to the synced board. Its old board is saved first as a backup:
     - Mac: `~/Library/Application Support/Docboard/Backups/`
     - iPad: *Files › On My iPad › Docboard › Backups*
   - **Replace with this device's board.** Drive (and then the other device) switches to this one.

After that there's nothing to do. A cloud icon in the header shows the state: synced, syncing, offline, or "sign in again". Click it for details or **Sync now**.

**Stop syncing** (in the same window) signs out on that device. The board stays on the device and in Drive.

## What's in the Docboard folder

```
Docboard/
  devices/<device id>.json   each device's copy of the board (text only, small)
  media/<sha256>.jpg|png|pkdrawing   stills, ink and iPad drawings, named by their content
```

Each device only ever writes its own file in `devices/`, so two devices can't overwrite each other. Every value in that file carries the time it last changed. Merging keeps the newest value of each field, and deleted shots leave a small "deleted at" marker. Images are uploaded once and never changed, so editing a shot's text doesn't re-upload its pictures. Don't edit these files by hand. Deleting the whole folder is safe: the next sync uploads the board again.

The code is in `mac/src/main/sync/` (core.js has the format and merge) and `ipad/Docboard/Sources/Sync*.swift` (SyncCore.swift mirrors core.js).

## Testing without Google

Both apps can sync through an ordinary folder instead of Drive, using the same format:

- Mac: `DOCBOARD_SYNC_FOLDER=/path/to/folder DOCBOARD_USER_DATA=/tmp/docboard-a npm run preview`
- iPad simulator: `xcrun simctl launch booted com.docboard.ipad -syncFolder /path/to/folder`
