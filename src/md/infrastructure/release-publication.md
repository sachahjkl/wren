# Release publication

The Windows updater follows GitHub's latest release. Keep the previous release current until all three packages pass.
Use one release creation with eight explicit assets. GitHub CLI stages the uploads in a draft before it publishes them.
If an upload fails, no new public release is ready. A retry leaves any existing draft or release in place.

The signed annotated tag identifies the last commit that changed the changelog on master. Require successful master CI.
A retry on master uses the repaired workflow and also requires successful CI for the tagged commit.
Both builds and the Apple Silicon image use the tagged commit. Compare the signed tag object again immediately before
creation. The GitHub API cannot reserve the tag reference or bind creation to an expected tag object. This repository
has no active tag protection rules. During post-publication review, confirm the reference still names the signed object.

The release owner checks the disk image and the Finder, home and installed document captures before signing the tag.
Two Darwin runs for the same commit can produce different disk images. The tag signs the SHA-256 digest of the image
that passed review, in a single `macOS-SHA256` line in the second message paragraph. The v0.19.1 captures show a font
defect. Its tag has no digest and fails the same check as any tag without this field.

Trame checks the successful Darwin master push, the artifact and the image format. Compare the selected image bytes
with the signed digest before transferring the image and checksum by the current run's artifact ID. In the Windows job,
check the image against the same signed digest and compare the checksum record byte for byte. Any change to the disk
image requires a new review and a new signed tag. Keep the old tag in place.

Linux archive names omit build labels. Check the extracted browser's version and build type. Require both executables,
the original Wren licence, the versioned README and the Vault notices. Verify the archive again after transfer.
Linux and macOS checksum records use two spaces before the file name and end with LF. Git Bash can use an asterisk
for binary input, so Windows checks the digest and the record bytes directly.

The manual Windows check uses the release name. A preview label skips the changelog and Vault pin checks.
