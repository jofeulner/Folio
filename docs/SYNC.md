# iCloud Drive
Users choose a workspace folder of their own in iCloud Drive in the Finder. The prototype needs neither its own server nor a CloudKit container. Folio writes files, the operating system transfers them. Offline, only locally available content can be opened.

## Write sequence
1. When loading, remember the revision and the fingerprint of the original bytes. Before overwriting, read the current file again under NSFileCoordinator and compare. Create new files only at free paths.
2. If they match, back up a local previous version outside the synced folder and replace the new file atomically. Errors preserve the draft and the last valid state.
3. If they differ, or the file was deleted externally, do not overwrite the original. Save the local draft as a separate page with a new ID and the suffix "Konfliktkopie". Show both versions. Offer a local rescue copy if writing fails.
4. Observe external changes through NSFilePresenter and read again on activation. Update only clean pages automatically. Recognize our own write events by revision. Make unresolved NSFileVersion conflicts visible and preserve all versions before resolving them.
5. Show iCloud files that are not downloaded as pending and request the download if needed. Never interpret missing availability as an empty workspace.

Comparing versions does not detect changes on a second Mac working offline that are not known yet. Therefore run real multi-device tests. Local backups are not a complete backup.
