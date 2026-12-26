# Security policy

Kurbel lets AI agents read your media, write files and start Apple's apps in the background. Reports are very welcome. Only the newest version gets fixes.

## Report a problem

Please don't open a public issue. On GitHub, open this repository's **Security** tab and choose **Report a vulnerability**. Include the versions of Kurbel, macOS and the app involved, what an attacker could do, and the steps. Remove personal data first.

## What counts

- An existing file being overwritten or deleted
- A library changing although it was only read
- Another user account on the same Mac reaching Kurbel
- A crafted Motion or FCPXML file making Kurbel read files or run programs it shouldn't
- An agent clicking or typing in an app you didn't choose, or after you pressed Stop
- An agent answering a request that was meant for you

## Known and accepted

- Agents can read any media file or Motion document your account can open. Your AI app decides which tools they may use.
- Asking you before a change to an existing library, an open Blender scene or an open Logic project is an instruction to the agent. Kurbel doesn't enforce it.
- Any program running under your account can start Kurbel, as with every local tool of this kind.
- An update is built from the source of a GitHub release, after a click. It trusts this repository, like the first installation did. A ready-made app, if a release ever has one, must be signed by the team that signed the installed copy.
- The log contains file paths and names.
- An agent can be misled by text inside a file it reads.
