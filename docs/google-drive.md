# Google Drive (`drive.file` + Google Picker)

Google Drive uses only the non-sensitive `drive.file` scope and Google Picker.
The user selects the exact audio files Platterhead may read; the app never asks
for folder-wide Drive access.

## Google Cloud setup

The app reads the Google Drive client from
`TONEARM_GOOGLE_DRIVE_PICKER_CLIENT_ID`. There is no separate readonly Google
Drive client anymore.

1. Enable the **Google Drive API** and **Google Picker API**
   (`picker.googleapis.com`) in the project.
2. In **Google Auth Platform → Data Access**, add only:

   `https://www.googleapis.com/auth/drive.file`

   Do not add `drive.readonly` to this project.
3. Confirm the OAuth client is the iOS client with bundle ID
   `guru.parso.tonearm` and the Apple Team ID `3264Y8YUGV`.
4. The reversed redirect scheme is
   `com.googleusercontent.apps.723924666588-gnff0cec7i2vkqr01jheppjhi2mmkbnl`.
5. Add test users while the consent screen is in **Testing**.

The app requests `access_type=offline`, `prompt=consent`,
`trigger_onepick=true`, `allow_multiple=true`, and audio MIME filtering.

## Expected callback

Google Picker appends `picked_file_ids` to the OAuth redirect:

```text
com.googleusercontent.apps.<id>:/oauth2redirect?picked_file_ids=ID1,ID2&code=...&state=...
```

Platterhead stores those IDs on the source and fetches metadata/media with the
Drive API. It does not list folders.

## Important limitations

- `drive.file` grants access to the files the user picks, not to a picked
  folder's children. The UI therefore asks for files, not folders.
- There is no automatic “new files in this folder” sync. The user reopens the
  Picker to add more files.
- The desktop/mobile Picker is an OAuth redirect flow, not a native iOS picker.
  Google documents it as opening in the system browser; the app uses
  `ASWebAuthenticationSession`. Some integrations report that `trigger_onepick`
  needs a Web-application OAuth client with an HTTPS redirect. Validate the
  actual redirect on a physical device before relying on it.
- The Google Drive connector is now this Picker flow. It requests only
  `drive.file`; there is no readonly Google Drive connector in the app.

## Upgrade behavior

Schema migration v58 removes legacy readonly Google Drive sources and tracks,
plus any short-lived Picker-prototype sources. Those libraries cannot be used
with `drive.file` because their files were never selected through the Picker.
Deletion goes through the existing source → album/track/asset/playlist-item
cascades, so no orphan rows are left behind. Re-add Google Drive and select the
files again.

## Test checklist

1. Add **Google Drive** from Add Remote Library.
2. Confirm the Google consent screen shows only `drive.file`.
3. Select multiple audio files in Google Picker.
4. Confirm only those files appear in the new source.
5. Play a file, then relaunch and play it again.
6. Reconnect the source and add another file; confirm the selection merges.
7. Try to access an unpicked file ID; Google should refuse it.
