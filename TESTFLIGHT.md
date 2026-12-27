# Pushing Reloc to TestFlight

> **Status for this repo:** the one-time setup is already done — bundle ID `com.chasewyrick.reloc` is registered, the App Store Connect app **Reloc Controller** (`id 6851807336`) exists, the App Store Connect team key `YF3NHR2LG7` (Admin) is stored as the four repository secrets the workflow expects, and build **1.0.5 (2)** is processed (`VALID`) and delivered to the internal group **Reloc Testers** (build `1.0.4 (1)` is still there) with `chasewyrick@icloud.com` invited. On the iPhone, install TestFlight, sign in with that Apple ID, accept the invite, and install Reloc Controller. The steps below are kept for reference and for rotating credentials later.

TestFlight is Apple's beta distribution service. Uploading to it requires a **paid Apple Developer Program membership** and **App Store Connect access** tied to your Apple ID. Those credentials are not stored on this PC or in this repo, so the actual upload has to be triggered by you — everything else is ready and automated in `.github/workflows/testflight.yml`.

Once the one-time setup below is done, pushing a new build to TestFlight is just: **Actions → Upload to TestFlight → Run workflow** (or `gh workflow run testflight.yml`).

> **Use internal testing, not external.** Internal testers (up to 100 people on your own team) get builds without Beta App Review. External testing requires Apple's Beta App Review, and a location-spoofing utility is very likely to be rejected there.

## One-time setup

### 1. Enroll in the Apple Developer Program

- Go to <https://developer.apple.com/programs/enroll/>, sign in with your Apple ID (with two-factor authentication on), and enroll as an Individual for **$99/year**.
- When it's active, open <https://developer.apple.com/account> → **Membership details** and copy your **Team ID** (10 characters).

### 2. Register the bundle ID (only if it is not there yet)

- <https://developer.apple.com/account/resources/identifiers> → **+** → **App IDs** → **App**.
- Description: `Reloc`, Bundle ID: **Explicit** `com.chasewyrick.reloc` (must match the Xcode project). Register it.

### 3. Create the app in App Store Connect

- <https://appstoreconnect.apple.com> → **Apps** → **+** → **New App**.
- Platform **iOS**, Name: pick a name that is free on the App Store (this repo's app record is named **Reloc Controller** because "Reloc" was already taken; the home-screen name stays "Reloc"), Primary Language, Bundle ID `com.chasewyrick.reloc`, SKU (anything unique, e.g. `reloc-ios-001`), User Access: Full Access. Create.
- You do **not** need to fill in screenshots, pricing, privacy details, etc. to test internally. The app only needs to exist.

### 4. Make an App Store Connect API key (Team Key)

- <https://appstoreconnect.apple.com> → **Users and Access** → **Integrations** → **App Store Connect API** → **Team Keys** → **+**.
- Name: `Reloc CI`, Access: **Admin** (or **App Manager**).
- Click **Generate**, then **Download API Key**. You get a file named `AuthKey_XXXXXXXXXX.p8` — this is the only time Apple lets you download it. Note the **Key ID** (the `XXXXXXXXXX` part) and the **Issuer ID** shown above the key list.
- The GitHub workflow uses this key to create the distribution certificate/profile and upload the build, so no Mac or certificate files are needed.

### 5. Add four GitHub secrets to `chasewyrick/RelocApp`

You can add them at <https://github.com/chasewyrick/RelocApp/settings/secrets/actions> or with `gh` (not on PATH on this PC — use the full path, or add `C:\Users\chase\AppData\Local\Programs\GitHubCLI\bin` to PATH).

| Secret | Value |
|---|---|
| `APPLE_TEAM_ID` | Your 10-character Team ID |
| `ASC_KEY_ID` | The Key ID (`XXXXXXXXXX`) |
| `ASC_ISSUER_ID` | The Issuer ID (UUID) from the API keys page |
| `ASC_KEY_P8_BASE64` | The `AuthKey_XXXXXXXXXX.p8` file, base64-encoded on a single line |

PowerShell (run on this PC, replace the placeholders and the file path):

```powershell
$gh = 'C:\Users\chase\AppData\Local\Programs\GitHubCLI\bin\gh.exe'
$repo = 'chasewyrick/RelocApp'

& $gh secret set APPLE_TEAM_ID -R $repo --body 'YOURTEAMID'
& $gh secret set ASC_KEY_ID -R $repo --body 'XXXXXXXXXX'
& $gh secret set ASC_ISSUER_ID -R $repo --body '00000000-0000-0000-0000-000000000000'

$keyFile = "$HOME\Downloads\AuthKey_XXXXXXXXXX.p8"
$b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($keyFile))
$b64 | & $gh secret set ASC_KEY_P8_BASE64 -R $repo

& $gh secret list -R $repo
```

macOS / Linux equivalent for the key:

```bash
base64 -i AuthKey_XXXXXXXXXX.p8 | tr -d '\n' | gh secret set ASC_KEY_P8_BASE64 -R chasewyrick/RelocApp
```

## Upload a build

1. Open <https://github.com/chasewyrick/RelocApp/actions/workflows/testflight.yml> → **Run workflow** → **Run workflow**. Or:

   ```powershell
   & 'C:\Users\chase\AppData\Local\Programs\GitHubCLI\bin\gh.exe' workflow run testflight.yml -R chasewyrick/RelocApp
   ```

2. The workflow runs on a macOS runner: it installs your API key, archives **Reloc** with App Store distribution signing (creating the certificate and provisioning profile automatically), and uploads the archive to App Store Connect.
3. Wait for the green check, then give Apple 5–15 minutes to process the build. You'll usually get an email when it's ready; progress is visible under **TestFlight** in App Store Connect.

Build numbers: the workflow uses the GitHub run number if you don't pass one, so each run gets a unique build number automatically. If you re-run the *same* run, pass a fresh number in the optional **build_number** field.

## Put the build on your iPhone

1. In App Store Connect → your app → **TestFlight** → **Internal Testing** → **+** to create a group (e.g. `Me`).
2. Add yourself as an internal tester: enter the email address of your Apple ID and select the group. (Your Apple ID must be a member of the team — as the account holder you already are.)
3. Under **Builds**, assign the processed build to the group. Fill in "What to Test" if asked.
4. On the iPhone install **TestFlight** from the App Store, open the invitation email (or TestFlight → Redeem), accept, and install **Reloc**.

Internal TestFlight builds expire after **90 days**; upload a new build to keep testing. Unlike free-IPA sideloading, TestFlight builds are signed by Apple and last the full 90 days without re-signing.

## Troubleshooting

| Symptom in the workflow log | Fix |
|---|---|
| `Repository secret ... is not set` | Add the four secrets from step 5. |
| `No suitable application records were found` | The app record is missing in App Store Connect, or its bundle ID isn't `com.chasewyrick.reloc` (step 3). |
| `Authentication failed` / 401 | Key ID or Issuer ID mismatch, or `ASC_KEY_P8_BASE64` isn't a single-line base64 of the `.p8` file. Regenerate the secret. |
| Signing / provisioning errors | Use a **Team Key** (not an Individual key) with **Admin** or **App Manager** access, and check `APPLE_TEAM_ID`. |
| `bundle version must be higher` / duplicate build | Re-running the same workflow run reuses the run number. Run the workflow again (new run number) or set **build_number**. |
| Build stuck on "Processing" | Normal for a few minutes; Apple emails you on completion. Check TestFlight → Builds for compliance prompts. |

## Notes

- The app includes `Reloc/PrivacyInfo.xcprivacy` (declares `UserDefaults` under required-reason APIs) and sets `ITSAppUsesNonExemptEncryption = false`, so the upload doesn't stall on those prompts.
- This PC cannot upload to TestFlight itself — there is no Xcode or Apple account here — the workflow does the upload from GitHub's macOS runners using the credentials you add.
- Nothing about the app's purpose changes on TestFlight: keep the iPhone below iOS 27.3.1, and remember that external TestFlight testing would require Beta App Review.
