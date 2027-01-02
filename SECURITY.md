# Security Policy

## Reporting a vulnerability

Please do not open a public issue for a security problem. Use GitHub's private vulnerability reporting instead: open the repository's **Security** tab and choose **Report a vulnerability**. This creates a private advisory visible only to you and the maintainers.

Include what you found, how to reproduce it, the Gauge version or commit, your macOS version and Mac model (`sysctl -n hw.model`). You can expect an acknowledgement within a few days; this is a volunteer project, so there is no guaranteed response time.

## Supported versions

Only the latest release (and `main`) receives security fixes. Update to the newest version to get them: Gauge checks for updates itself once you allow it, or download it from [GitHub Releases](https://github.com/kevalgangani/gauge/releases/latest).

## Scope

In scope:

- The Gauge app and the code in this repository.
- Access to the SMC (`AppleSMC` user client) and to the private HID sensor API, which are read-only (see [docs/PRIVATE_APIS.md](docs/PRIVATE_APIS.md)).
- Any future privileged helper (a root LaunchDaemon for features such as fan control). The foundation reserves a seam for it (`PrivilegedOperations`) but ships none; once it exists, its XPC interface, code-signing checks and privilege boundaries are in scope and will be reviewed with particular care.
- What Clipboard saves, what it leaves out or hides, and the requests of its link previews (see [Clipboard](#clipboard)).
- The update mechanism: Sparkle's update check, the `appcast.xml` feed and the `.dmg` it downloads, which are signed with the project's EdDSA key and checked against the key built into the app.

Out of scope: vulnerabilities in macOS itself, or in third-party dependencies that should be reported upstream (tell us too if Gauge is affected).

## Clipboard

Clipboard is off until you turn it on. These are its limits, so that you can decide what to trust it with.

- **Where it is.** What you copy is saved in `~/Library/Application Support/<bundle id>/Clipboard/`, in files with access for your user account only. Time Machine leaves them out. While Gauge reads the text in an image, a copy of the image is in a private temporary folder. It is deleted afterwards, or at the next start.
- **Not encrypted.** Gauge doesn't encrypt it. Any program running as you can read the files, as it can read the clipboard. FileVault, if you have turned it on, protects them while the Mac is off.
- **Never saved,** unless you change the settings: what an app marks as concealed, temporary or generated, and what is copied in Passwords, Keychain Access or 1Password. You can add apps, and words that keep a text from being saved. Both the app the copy names and the one in front count. Gauge notices a copy up to about half a second later, so after a quick switch the one in front can be the wrong one.
- **From your other devices.** Gauge recognises what your iPhone, iPad or another Mac puts on this Mac's clipboard by a mark of macOS, and doesn't read it. With "Save what is copied on other devices" on, it is saved too, and the list of apps may not keep it out. The marks, your words and the look of the text still count for it.
- **Only hidden.** A text that looks like a password, key or card number is saved, unencrypted like the rest. It shows as dots and isn't found by the search. You can have such texts not saved instead.
- **Not recognised.** No list catches every password. One made of words, or within a longer text, is saved like any other text. So is a secret in a link or in an image, and the text in images can be searched.
- **Deleting.** A deleted item leaves the list and the search at once. Pieces of it can stay in the database until Gauge rewrites the file: right after Clear History, otherwise with an hourly cleaning while Clipboard is on. That waits while you copy or paste, while the history is open and while the disk is nearly full. While Clipboard is off nothing expires and only Clear History erases: what is there stays, also past the limits, until you clear it or turn Clipboard on again.
- **Link previews** are off until you agree to them. Then Gauge opens the web links you copy. Each link's site gets the whole address, as you copied it, and your IP address. Sites it redirects to, or that have the page's image or icon, see your IP address too. Gauge adds no cookies and doesn't name itself. It skips links that look like sign-in, password reset or local network links, but no list catches every one-time link: one can be opened, and used up by that.
- **Copied files.** Gauge saves where they are, not what is in them. Quick Look in the history opens the file itself, so macOS can ask you to let Gauge use files in Desktop, Documents, Downloads or on another disk. You can refuse: then only that preview is missing.
- **Screen sharing.** The history is hidden from screen sharing and screenshots at first. That relies on the other app respecting a mark macOS gives the window, and some apps that record the screen may still show it.

## Privacy

Gauge has no telemetry. Its only network requests are Sparkle's update check, after consent, the opt-in public-address lookup, every 10 minutes and after network changes while it is on (geojs.io), and Clipboard's opt-in link previews, to the sites of the links you copy. See the Privacy section of the [README](README.md).
