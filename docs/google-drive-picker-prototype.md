# Google Drive Picker prototype (`drive.file`)

This is the test path for a Google Drive connector that uses only the
non-sensitive `drive.file` scope and lets the user select the exact audio files
Platterhead may read. It is intentionally separate from the existing
`Google Drive` connector, which uses the restricted `drive.readonly` scope and
keeps folder browsing.

## Google Cloud setup

Use the same OAuth client ID and reversed-client-ID redirect as the existing
Google Drive connector, unless you are testing in a disposable project.

1. Enable the **Google Drive API** and **Google Picker API**
   (`picker.googleapis.com`) in the project.
2. In **Google Auth Platform → Data Access**, add:

   `https://www.googleapis.com/auth/drive.file`

   Keep `drive.readonly` only if the existing Google Drive connector must keep
   working in the same build. A production app that offers only the Picker
   connector should remove `drive.readonly`; otherwise the project still has a
   restricted scope and is still subject to restricted-scope review/CASA.
3. Confirm the OAuth client is the iOS client with bundle ID
   `guru.parso.tonearm`. The redirect is the existing reversed-client-ID scheme.
4. Add test users while the consent screen is in **Testing**.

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
- Because the existing Google Drive connector remains in the same build, the
  app still requests `drive.readonly` when that connector is used. The Picker
  prototype alone removes the restricted-scope/CASA requirement; the combined
  app does not.

## Test checklist

1. Add **Google Drive (Picker)** from Add Remote Library.
2. Confirm the Google consent screen shows only `drive.file`.
3. Select multiple audio files in Google Picker.
4. Confirm only those files appear in the new source.
5. Play a file, then relaunch and play it again.
6. Reconnect the source and add another file; confirm the selection merges.
7. Try to access an unpicked file ID; Google should refuse it.
