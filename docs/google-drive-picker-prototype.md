# Google Drive Picker prototype (`drive.file`)

This is the test path for a Google Drive connector that uses only the
non-sensitive `drive.file` scope and lets the user select the exact audio files
Platterhead may read. It is intentionally separate from the existing
`Google Drive` connector, which uses the restricted `drive.readonly` scope and
keeps folder browsing.

## Google Cloud setup

Use a separate OAuth client from the existing Google Drive connector. The app
reads it from `TONEARM_GOOGLE_DRIVE_PICKER_CLIENT_ID`; the old
`TONEARM_GOOGLE_DRIVE_CLIENT_ID` remains untouched for the readonly connector.

1. Enable the **Google Drive API** and **Google Picker API**
   (`picker.googleapis.com`) in the project.
2. In **Google Auth Platform → Data Access**, add only:

   `https://www.googleapis.com/auth/drive.file`

   Do not add `drive.readonly` to this project. That is the point of the
   prototype: verify the Picker flow on a project with no restricted scope.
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
  Google documents it as opening in the system browser; this prototype uses
  `ASWebAuthenticationSession`. Some integrations report that `trigger_onepick`
  needs a Web-application OAuth client with an HTTPS redirect. Validate the
  actual redirect on a physical device before relying on it.
- The existing Google Drive connector remains in the same build and still uses
  the old client ID plus `drive.readonly`. The Picker connector uses the new
  client ID and requests only `drive.file`. For this test, choose the Picker
  connector; the old readonly connector is untouched.

## Test checklist

1. Add **Google Drive (Picker)** from Add Remote Library.
2. Confirm the Google consent screen shows only `drive.file`.
3. Select multiple audio files in Google Picker.
4. Confirm only those files appear in the new source.
5. Play a file, then relaunch and play it again.
6. Reconnect the source and add another file; confirm the selection merges.
7. Try to access an unpicked file ID; Google should refuse it.
