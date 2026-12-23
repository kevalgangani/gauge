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
- The update mechanism: Sparkle's update check, the `appcast.xml` feed and the `.dmg` it downloads, which are signed with the project's EdDSA key and checked against the key built into the app.

Out of scope: vulnerabilities in macOS itself, or in third-party dependencies that should be reported upstream (tell us too if Gauge is affected).

## Privacy

Gauge has no telemetry. Its only network requests are Sparkle's update check, after consent, and the opt-in public-address lookup, every 10 minutes and after network changes while it is on (geojs.io). See the Privacy section of the [README](README.md).
