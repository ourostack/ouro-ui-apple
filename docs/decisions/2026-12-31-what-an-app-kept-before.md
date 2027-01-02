# 2026-12-31: OuroApp opens what an app kept before its behaviour was shared code

Status: accepted, as part of the preview. Issues: [#991](https://github.com/ourostack/ouro-ui-apple/issues/991), [#992](https://github.com/ourostack/ouro-ui-apple/issues/992), [#988](https://github.com/ourostack/ouro-ui-apple/issues/988).

## Context

Poopalz is the first app with people using it to move to `OuroApp` ([poopalz#618](https://github.com/ourostack/poopalz/issues/618)). Its iPhone app keeps settings in `UserDefaults`, some keys under a second Keychain service in iCloud Keychain, and private pictures in files that are shut while the phone is locked. `OuroAppStore` could say none of that, so an update would have forgotten who is signed in, lost the key to a backed-up log and left new pictures less private.

The jobs, for people first:

- After an update, my app still knows me, my choices and my private log.
- What I was told is private stays as private as it was.
- For whoever writes the app: move to shared code without a step that copies everything over, and go back if it goes wrong.

## Decision

1. **The store reads and writes the old places. It doesn't copy them.** There is no moment when half is moved, and an older version of the app still reads what the new one saved.
2. **Three functions on `OuroAppStore`, and an app that calls none is unchanged.** The shared code asks for the same jobs by name, so it doesn't know where an app keeps things.
3. **A date is `{"$date": milliseconds}` and bytes are `{"$bytes": "base64"}`.** The shared code has to be able to write back the kind it read. Core's cases already write bytes as `$bytes`, and a message's `now` is milliseconds since 1970. A date reads as whole milliseconds, so shared code always gets an integer.
4. **What reads the same as before is kept as the object it was.** Milliseconds are coarser than a `Date`, so saving one back would otherwise move it. A date the shared code moves to another place or setting is matched to the one it read by its milliseconds, because Poopalz compares two saved dates with `==`. Two different dates in one millisecond can be taken for each other, which moves one by less than that. Text is compared by its bytes, because Swift takes two spellings of an accented letter for the same.
5. **What can't be kept as it was asked is `refused`,** such as a `null` inside a dictionary or a date that isn't a whole number. `UserDefaults` stops the app when it's given a value it can't hold.
6. **`null` removes a setting,** because that is how an app clears one in `UserDefaults`, and there is no job that deletes a setting.
7. **A key's place follows from how its name starts.** Accounts can hold ids nobody knows when the app is built, so a list of names can't work. The start is left out of the account, because items that exist have accounts without one.
8. **Writing over an item in another service leaves when it can be read.** The first service still sets that on every write, as it did.
9. **A protected file is shut before its first byte is written,** and a save that can't have the protection fails. A job of the app's own can save there without the store, so each time the host opens the store it protects whatever in the folder isn't.

**Left out:** a job that lists a folder and one that deletes a key, which are core's to add; and moving settings that `OuroApp` has already saved in files, because no app has shipped with it.

## How it's proved

`Tests/OuroAppTests/KeptBeforeTests.swift` writes with plain `UserDefaults` and plain Keychain calls, reads through the store, changes it there, and reads it back with the plain calls. The Keychain tests need an iPhone simulator, which `.github/workflows/app-host.yml` runs on every pull request that touches them.

The protection tests record what the store asks the system for, and when.

`Tests/OuroAppTests/RealPhoneTests.swift` asks iOS how each file is protected. A simulator can't say, so the tests skip themselves there. They passed on an iPhone SE with iOS 26.3 on 1 January 2027 ([the run](https://github.com/ourostack/poopalz/actions/runs/53164785038)): a file in a protected folder has complete protection, also after it's written over and when it got there without the store, and a file outside the folder is as before. Nothing runs them on a phone by itself, so run them on one again after changing how files are saved.

**Not proved,** because that phone has no passcode, and a phone without one never shuts its files: that a protected file can't be read while the phone is locked, and that the shared code doesn't start, and so can't take a setting for missing, between a restart and the first unlock, and then reads the real settings. [poopalz#753](https://github.com/ourostack/poopalz/issues/753) tries both on a tester's phone before Poopalz's switched app goes to the App Store.

## Prior art

| Find | Mark | Why |
| --- | --- | --- |
| [MongoDB Extended JSON](https://www.mongodb.com/docs/manual/reference/mongodb-extended-json/) | borrow | A one-key object, such as `{"$date": …}`, carries a kind JSON lacks. Ours has one form for each. |
| Android's [`SharedPreferencesMigration`](https://developer.android.com/topic/libraries/architecture/datastore) | ignore | It copies the old settings into a new store and deletes them, so an older version of the app finds nothing. |
| [`UserDefaults`](https://developer.apple.com/documentation/foundation/userdefaults) | adopt | It's where the settings are. |
| Apple on [iCloud Keychain items](https://developer.apple.com/documentation/security/ksecattrsynchronizable) | adopt | A query finds a synced item only when it asks for one, so the app has to say which it kept. |
| Apple on [encrypting your app's files](https://developer.apple.com/documentation/uikit/encrypting-your-app-s-files) | adopt | Complete protection is what "shut while the phone is locked" is called there. |
