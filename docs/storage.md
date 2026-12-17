# Local storage and credentials

StudyKing provisions a random 256-bit Hive key on first use and stores it through Flutter Secure Storage. Base64 encodes those bytes for the platform store. There is no password derivation or build-time production key. A missing key on an existing installation stops startup. Never reset the secure store to troubleshoot a read failure. Restore the original key and data together. To rotate the key, verify a password-protected backup, provision a fresh installation and restore the backup before retiring the old installation.

The first encrypted startup copies each legacy box into encrypted staging, flushes it, records the migration phase and only then replaces the original. If interrupted after staging, startup restores from the encrypted copy. Do not remove staging files. Hive encrypts values. File names, record keys and sizes can still reveal metadata. Hive's checksum is not an authenticity guarantee.

API keys migrate separately into secure storage. On web, API credentials last only for the current page session and the LLM response cache is disabled. Browser storage and its key are tied to the same origin. Scripts running in that origin can access the data. Use a private browser profile on shared machines.

There is deliberately no in-app lock screen, PIN or biometric gate: anyone holding an unlocked device can reach the data. Rely on the device lock, and keep the Hive key in the platform secure store. Earlier builds exposed a `requireAuthentication` flag and a `sessionTimeout` constant that nothing enforced; they were removed rather than left as a false claim of a control (#1504).

The initializer owns open handles. Repositories borrow them for the lifetime of the app. Only call HiveInitializer.closeAll after stopping all users, such as during test teardown or sign-out.
