# Changelog

## [0.29.0](https://github.com/mittolabs/helmy/compare/v0.28.1...v0.29.0) (2026-12-18)


### Features

* **hands:** hands works on windows and linux ([#137](https://github.com/mittolabs/helmy/issues/137)) ([582c810](https://github.com/mittolabs/helmy/commit/582c810284452c7930dc760ec93b5bff5bb45f34))


### Bug Fixes

* **hands:** voice goes on when the microphone changes ([#136](https://github.com/mittolabs/helmy/issues/136)) ([973fe0f](https://github.com/mittolabs/helmy/commit/973fe0f86c1aff459e5222ffc87930ca83833feb))

## [0.28.1](https://github.com/mittolabs/helmy/compare/v0.28.0...v0.28.1) (2026-12-17)


### Bug Fixes

* **chat:** a long command run with secrets no longer hides Go ahead ([37cdc62](https://github.com/mittolabs/helmy/commit/37cdc6263dc3ce3216235d376e861a324ee1de74))
* **chat:** a waiting command says in plain words what it will do ([3cef3ad](https://github.com/mittolabs/helmy/commit/3cef3ad220cb0a6f262cf9cb4ef4df79f74a0f68))
* **chat:** commands held while an answer went on keep their card ([a6121d1](https://github.com/mittolabs/helmy/commit/a6121d166e422048e4e573217df8bed40b3aef78))
* **chat:** commands that only look no longer wait for your yes ([d604ec3](https://github.com/mittolabs/helmy/commit/d604ec38eb2759373d358b9b1bbfc9e1b6c43ce5))
* **hands:** hands hears you through bluetooth earbuds ([d53f44c](https://github.com/mittolabs/helmy/commit/d53f44c8110087184dfe7b101fb6fb86884b2c2b))

## [0.28.0](https://github.com/mittolabs/helmy/compare/v0.27.0...v0.28.0) (2026-12-17)


### Features

* **hands:** a new look, your own corner, a marker, and only your voice ([13af66b](https://github.com/mittolabs/helmy/commit/13af66b6fc8f66ae7e8e0f7624ad5d1a9b8e34f1))
* **mascot:** helmy has a rounder, friendlier body in the app ([2b62b29](https://github.com/mittolabs/helmy/commit/2b62b29e7a84e55d17a1801e9d8f12f5d0cbd675))
* **workspaces:** keep work and personal chats on the right accounts ([c087d05](https://github.com/mittolabs/helmy/commit/c087d058962ff7a4113af88d78841b97a660e578))


### Bug Fixes

* **chat:** commands waiting for you show in full, together in one card ([830a8c9](https://github.com/mittolabs/helmy/commit/830a8c9dfd44ec37bf6a733b9b3e75eb4ea1c1de))

## [0.27.0](https://github.com/mittolabs/helmy/compare/v0.26.0...v0.27.0) (2026-12-16)


### Features

* **chat:** /clear starts a fresh session in the same chat ([#113](https://github.com/mittolabs/helmy/issues/113)) ([88fa564](https://github.com/mittolabs/helmy/commit/88fa56408cc814ff884ee91b17d1f38990040572))
* **chat:** a chat can span other repositories ([#119](https://github.com/mittolabs/helmy/issues/119)) ([f5c694c](https://github.com/mittolabs/helmy/commit/f5c694c20870c76585a37c94af1386282a22988a))
* **chat:** a control room, not an assistant (0017, phase 1 part 1) ([#106](https://github.com/mittolabs/helmy/issues/106)) ([b7245a4](https://github.com/mittolabs/helmy/commit/b7245a45e8b68639105bddae9565b9f6d073e2a0))
* **chat:** a finished answer's work folds into one line ([#115](https://github.com/mittolabs/helmy/issues/115)) ([38beb2c](https://github.com/mittolabs/helmy/commit/38beb2ca2f4e3ee1bb00fc3a77f3ec215b7b95c2))
* **chat:** allow edits by default, and step through approvals with shift+tab ([#107](https://github.com/mittolabs/helmy/issues/107)) ([02186c4](https://github.com/mittolabs/helmy/commit/02186c43ae1a6e3b32cd83ee13d616b9caf2440a))
* **chat:** auto says in the tray what it chose last, and why ([#108](https://github.com/mittolabs/helmy/issues/108)) ([db6351d](https://github.com/mittolabs/helmy/commit/db6351df9cdec4b50981d5d581a45dbd4bf2125f))
* **chat:** choose the folder or a new worktree before a chat's first message ([#117](https://github.com/mittolabs/helmy/issues/117)) ([45416ca](https://github.com/mittolabs/helmy/commit/45416cad8ffb53f22bcedae1d5642bdbcfa8c984))
* **chat:** each answer says what it took and used, and usage shows pace ([#114](https://github.com/mittolabs/helmy/issues/114)) ([12cc2b7](https://github.com/mittolabs/helmy/commit/12cc2b7c9e9122506262832c0f777345dae5fc1f))
* **chat:** esc stops the agent while it works ([#110](https://github.com/mittolabs/helmy/issues/110)) ([b4bd7c6](https://github.com/mittolabs/helmy/commit/b4bd7c64ff15c2fe1253a7b2a7ae18675a4f9258))
* **chat:** offer what helmy used to send by itself ([#112](https://github.com/mittolabs/helmy/issues/112)) ([18ee55b](https://github.com/mittolabs/helmy/commit/18ee55b979891edd9b6f76a8ba929ce10fda13f9))
* **chat:** reply to an answer, and ask about a selection in a side chat ([#116](https://github.com/mittolabs/helmy/issues/116)) ([531a208](https://github.com/mittolabs/helmy/commit/531a208db37f78a6e22addedfe32fc9ea300ee35))
* **chat:** sandbox commands, in claude code's own sandbox ([#121](https://github.com/mittolabs/helmy/issues/121)) ([7fa2f29](https://github.com/mittolabs/helmy/commit/7fa2f29b54a3eb59270cd7aaccdef0b439a4ce18))
* **chat:** take up a github issue with #, and keep it on the chat ([#118](https://github.com/mittolabs/helmy/issues/118)) ([1854e3f](https://github.com/mittolabs/helmy/commit/1854e3f805077acd41eb574ce242b27fb8e8bc30))
* **connect:** move a chat to another of your computers ([#126](https://github.com/mittolabs/helmy/issues/126)) ([a151a97](https://github.com/mittolabs/helmy/commit/a151a97d33928cb8ebb0ce961fec32492c98383a))
* **connect:** other computers: their room, their chats and their localhost here ([#123](https://github.com/mittolabs/helmy/issues/123)) ([a2f48ba](https://github.com/mittolabs/helmy/commit/a2f48ba1f828f2280e189cfe6847327f26957852))
* **hands:** use the computer's apps for the person, by voice or typing ([18713c0](https://github.com/mittolabs/helmy/commit/18713c06e92e4367c535cdb3a3374442f94d997b))
* **mascot:** bring back helmy's warm face ([c1214c3](https://github.com/mittolabs/helmy/commit/c1214c3c90ab1ec0230568d550d7d3a81c02351a))
* **mascot:** helmy is f1, grown up, with a white face on black glass ([#128](https://github.com/mittolabs/helmy/issues/128)) ([4aae6b9](https://github.com/mittolabs/helmy/commit/4aae6b93aa063d80695e19f9129eafb970f4ecd2))
* **mascot:** helmy's head is f1's with today's faces, light and dark ([#127](https://github.com/mittolabs/helmy/issues/127)) ([714c9dd](https://github.com/mittolabs/helmy/commit/714c9dd4317cfef65078e96e9d2706e5bc1c9a52))
* **shell:** choose what each chat row shows ([#122](https://github.com/mittolabs/helmy/issues/122)) ([fc40a58](https://github.com/mittolabs/helmy/commit/fc40a58b48ff91b6d9db31758e8007e9683d5aad))


### Bug Fixes

* **chat:** ask a long chat to wrap up once per message, never in a loop ([#104](https://github.com/mittolabs/helmy/issues/104)) ([c065bef](https://github.com/mittolabs/helmy/commit/c065befae43c660915e43d738a11baf1b2f0cbfc))
* **chat:** away says what happens under the chat's approvals ([#111](https://github.com/mittolabs/helmy/issues/111)) ([ca80941](https://github.com/mittolabs/helmy/commit/ca809411ce5b98812b61b8e261d38367297a40ec))
* **mascot:** helmy's face is cream, the trim's own color, not white ([#129](https://github.com/mittolabs/helmy/issues/129)) ([ecb66ed](https://github.com/mittolabs/helmy/commit/ecb66edb0cf12eb96dd489650f719a2c9c4b10b2))


### Performance Improvements

* **chat:** a chat held to one connection waits on no routing ([#120](https://github.com/mittolabs/helmy/issues/120)) ([9118233](https://github.com/mittolabs/helmy/commit/9118233159219cd7686b8589c28719e1855dc76c))
* **chat:** log how long a message waits for its route and first word ([#109](https://github.com/mittolabs/helmy/issues/109)) ([723af50](https://github.com/mittolabs/helmy/commit/723af504b2eea49ecd8efa69a2206b91101bb1ad))
* **routing:** read a message while the person pauses, not on send ([#124](https://github.com/mittolabs/helmy/issues/124)) ([a05fe15](https://github.com/mittolabs/helmy/commit/a05fe1562c5110c06555ac7f63a0861d27a4ae4f))

## [0.26.0](https://github.com/mittolabs/helmy/compare/v0.25.1...v0.26.0) (2026-11-18)


### Features

* **chat:** set a chat aside while it waits on someone or something, and have it come back ([51232da](https://github.com/mittolabs/helmy/commit/51232da237db5a0546e26cea5bc250e816eb7084))

## [0.25.1](https://github.com/mittolabs/helmy/compare/v0.25.0...v0.25.1) (2026-11-18)


### Bug Fixes

* **connections:** the phone's and chrome's page builds again ([43e5d0c](https://github.com/mittolabs/helmy/commit/43e5d0c7796b9da08e3aee73dad792fd50aa9547))

## [0.25.0](https://github.com/mittolabs/helmy/compare/v0.24.0...v0.25.0) (2026-11-18)


### Features

* **agents:** an agent's program can be chosen, and opencode desktop's is found by itself ([7ef9bc9](https://github.com/mittolabs/helmy/commit/7ef9bc92a7b8b7edb200feebf0b07646b5ea2ed4))
* **connections:** claude code, codex and ollama install with their progress shown, and say why when one stops ([7ef9bc9](https://github.com/mittolabs/helmy/commit/7ef9bc92a7b8b7edb200feebf0b07646b5ea2ed4))


### Bug Fixes

* **agents:** an agent's models show once it lists them, antigravity's included ([7ef9bc9](https://github.com/mittolabs/helmy/commit/7ef9bc92a7b8b7edb200feebf0b07646b5ea2ed4))
* **agents:** an opencode already installed on windows is found and starts ([7ef9bc9](https://github.com/mittolabs/helmy/commit/7ef9bc92a7b8b7edb200feebf0b07646b5ea2ed4))
* **app:** paths on windows are read the way windows writes them ([7ef9bc9](https://github.com/mittolabs/helmy/commit/7ef9bc92a7b8b7edb200feebf0b07646b5ea2ed4))

## [0.24.0](https://github.com/mittolabs/helmy/compare/v0.23.0...v0.24.0) (2026-11-17)


### Features

* **chat:** see your plans' usage in the top bar, with each plan's windows and resets on hover ([dbb38ac](https://github.com/mittolabs/helmy/commit/dbb38ac919125869db8f2a852a30820f220dff09))
* **vault:** helmy run works on Windows, and is now one program on macOS, Windows and Linux ([1530a63](https://github.com/mittolabs/helmy/commit/1530a63b71d8118eea7b2962c6823a5948d10faf))

## [0.23.0](https://github.com/mittolabs/helmy/compare/v0.22.0...v0.23.0) (2026-11-17)


### Features

* **connections:** an OpenCode already installed is used, rather than downloaded again ([3351985](https://github.com/mittolabs/helmy/commit/3351985816272b670e14f012c829ce9942a107bd))
* **design:** 3D models (.glb, .gltf, .stl, .obj) show on the design canvas, turning, and can be turned and zoomed when played ([3351985](https://github.com/mittolabs/helmy/commit/3351985816272b670e14f012c829ce9942a107bd))


### Bug Fixes

* **browser:** pages that declare no character set (where · showed as Â·) are now flagged to the agent, with the fix ([3351985](https://github.com/mittolabs/helmy/commit/3351985816272b670e14f012c829ce9942a107bd))
* **chat:** a file named with %20 for its spaces, or a Windows path, is found instead of "Not found" ([3351985](https://github.com/mittolabs/helmy/commit/3351985816272b670e14f012c829ce9942a107bd))
* **chat:** a link to a file with spaces in its path is a link, not raw text ([3351985](https://github.com/mittolabs/helmy/commit/3351985816272b670e14f012c829ce9942a107bd))
* **chat:** open projects in your editor on Windows and Linux ([1233749](https://github.com/mittolabs/helmy/commit/1233749185d36d2d5b415d479a50ea2081670d6a))
* **connections:** OpenCode installs on Windows, shows its download progress, and gives up a stalled download instead of waiting for ever ([1233749](https://github.com/mittolabs/helmy/commit/1233749185d36d2d5b415d479a50ea2081670d6a))
* **copy:** say this computer, its password store and its file manager, not the Mac's, on Windows and Linux ([1233749](https://github.com/mittolabs/helmy/commit/1233749185d36d2d5b415d479a50ea2081670d6a))
* **import:** find Claude Code and Codex chats to import on Windows ([1233749](https://github.com/mittolabs/helmy/commit/1233749185d36d2d5b415d479a50ea2081670d6a))
* **vault:** commands run with your secrets on Windows and Linux, in this computer's own shell ([1233749](https://github.com/mittolabs/helmy/commit/1233749185d36d2d5b415d479a50ea2081670d6a))
* **vault:** helmy run works on Linux too ([1233749](https://github.com/mittolabs/helmy/commit/1233749185d36d2d5b415d479a50ea2081670d6a))
* **vault:** keep secrets on Windows and Linux, in Credential Manager and the login keyring ([1233749](https://github.com/mittolabs/helmy/commit/1233749185d36d2d5b415d479a50ea2081670d6a))

## [0.22.0](https://github.com/mittolabs/helmy/compare/v0.21.0...v0.22.0) (2026-11-16)


### Features

* **chat:** the computer stays awake while a chat works, on macOS, Windows and Linux (Settings &gt; General, Stay awake while working) ([8af26ef](https://github.com/mittolabs/helmy/commit/8af26ef4d7ef8f4a4a51a52ec7f84d9a41a24a6b))
* **phone:** pairing codes work once and expire after 15 minutes; the phone's key is agreed on when the code is used and is never in the code ([c1b98a9](https://github.com/mittolabs/helmy/commit/c1b98a95e4b0bfdd26711666a9b70aed5ba081c0))
* **phone:** reach your computer from anywhere through Helmy Connect: phones pair and connect through connect.helmy.ke, sealed end to end, and the browser page opens over HTTPS ([c1b98a9](https://github.com/mittolabs/helmy/commit/c1b98a95e4b0bfdd26711666a9b70aed5ba081c0))
* **sidebar:** mark a chat as unread to come back to it ([8af26ef](https://github.com/mittolabs/helmy/commit/8af26ef4d7ef8f4a4a51a52ec7f84d9a41a24a6b))


### Bug Fixes

* **chat:** a chat whose agent session was gone ended every message with no answer; it now starts a fresh session, handed the conversation ([8af26ef](https://github.com/mittolabs/helmy/commit/8af26ef4d7ef8f4a4a51a52ec7f84d9a41a24a6b))

## [0.21.0](https://github.com/mittolabs/helmy/compare/v0.20.0...v0.21.0) (2026-11-16)


### Features

* **chat:** choose who approves a chat's actions (Helmy, you, or nobody), in Developer mode ([f61337e](https://github.com/mittolabs/helmy/commit/f61337e1c8320fae2babd1ff233e9e144d61023b))
* **chat:** have a chat plan first, starting the work when you approve its plan ([f61337e](https://github.com/mittolabs/helmy/commit/f61337e1c8320fae2babd1ff233e9e144d61023b))
* **chat:** see and copy a chat's sessions from the model picker ([f61337e](https://github.com/mittolabs/helmy/commit/f61337e1c8320fae2babd1ff233e9e144d61023b))
* **settings:** Developer mode is on by default, with every choice Helmy's until you make one ([f61337e](https://github.com/mittolabs/helmy/commit/f61337e1c8320fae2babd1ff233e9e144d61023b))

## [0.20.0](https://github.com/mittolabs/helmy/compare/v0.19.1...v0.20.0) (2026-11-16)


### Features

* **phone:** use Helmy from a phone's browser, with no app to install ([#82](https://github.com/mittolabs/helmy/issues/82)) ([0eb78c1](https://github.com/mittolabs/helmy/commit/0eb78c109a67af269e4fd4aa172d3c3999841351))

## [0.19.1](https://github.com/mittolabs/helmy/compare/v0.19.0...v0.19.1) (2026-11-16)


### Bug Fixes

* **icons:** the Android and Windows apps show Helmy's icon, not Flutter's ([#80](https://github.com/mittolabs/helmy/issues/80)) ([8cc36cc](https://github.com/mittolabs/helmy/commit/8cc36cc07033c9c39a8dbdb085a184233909c14d))

## [0.19.0](https://github.com/mittolabs/helmy/compare/v0.18.0...v0.19.0) (2026-11-15)


### Features

* **chat:** background agents can work on your other computers ([a08896d](https://github.com/mittolabs/helmy/commit/a08896d0495beeb311a26d4da8309c25012ed82c))
* **chat:** share a chat as a read-only link ([a08896d](https://github.com/mittolabs/helmy/commit/a08896d0495beeb311a26d4da8309c25012ed82c))

## [0.18.0](https://github.com/mittolabs/helmy/compare/v0.17.0...v0.18.0) (2026-11-15)


### Features

* **chat:** see how full a working chat's conversation is ([1cb5412](https://github.com/mittolabs/helmy/commit/1cb54125204d717fd363d527972205e1c0b2d58e))
* **chat:** set a goal with /goal, and Helmy keeps going until it's met ([1cb5412](https://github.com/mittolabs/helmy/commit/1cb54125204d717fd363d527972205e1c0b2d58e))
* **search:** the chats you open most come first in search ([1cb5412](https://github.com/mittolabs/helmy/commit/1cb54125204d717fd363d527972205e1c0b2d58e))
* **usage:** see this month's tokens per connection, cached and not ([1cb5412](https://github.com/mittolabs/helmy/commit/1cb54125204d717fd363d527972205e1c0b2d58e))


### Bug Fixes

* **download:** downloads stay available while a release is being built ([#75](https://github.com/mittolabs/helmy/issues/75)) ([01b338d](https://github.com/mittolabs/helmy/commit/01b338d375e89a1156def735ce441395159a5fbc))


### Performance Improvements

* **chat:** a long conversation you come back to is compacted first ([1cb5412](https://github.com/mittolabs/helmy/commit/1cb54125204d717fd363d527972205e1c0b2d58e))
* **chat:** a long turn ends its part early, so each step reads less ([1cb5412](https://github.com/mittolabs/helmy/commit/1cb54125204d717fd363d527972205e1c0b2d58e))

## [0.17.0](https://github.com/mittolabs/helmy/compare/v0.16.1...v0.17.0) (2026-11-15)


### Features

* **chat:** every chat is one conversation, with no threads to manage ([233bd48](https://github.com/mittolabs/helmy/commit/233bd48fb006f885cd96256fac9e8f6e80b6e111))
* **chat:** hand work to background agents, on any connection ([233bd48](https://github.com/mittolabs/helmy/commit/233bd48fb006f885cd96256fac9e8f6e80b6e111))


### Bug Fixes

* **chat:** a message after hours away goes on in the same conversation ([233bd48](https://github.com/mittolabs/helmy/commit/233bd48fb006f885cd96256fac9e8f6e80b6e111))

## [0.16.1](https://github.com/mittolabs/helmy/compare/v0.16.0...v0.16.1) (2026-11-15)


### Bug Fixes

* **chat:** a step with a huge command no longer freezes Helmy ([#70](https://github.com/mittolabs/helmy/issues/70)) ([ecb384e](https://github.com/mittolabs/helmy/commit/ecb384e6b0f9a6c82dad975775e772a8b7c681cb))

## [0.16.0](https://github.com/mittolabs/helmy/compare/v0.15.0...v0.16.0) (2026-11-14)


### Features

* **chat:** see a working chat's tokens, written and in all ([#68](https://github.com/mittolabs/helmy/issues/68)) ([9299a0f](https://github.com/mittolabs/helmy/commit/9299a0fe17ce25661adc30a8bdcd4ca6c9420303))

## [0.15.0](https://github.com/mittolabs/helmy/compare/v0.14.0...v0.15.0) (2026-11-14)


### Features

* **chrome:** send Helmy the page you're on, with what you selected ([#66](https://github.com/mittolabs/helmy/issues/66)) ([7579946](https://github.com/mittolabs/helmy/commit/75799463aaa250da742d8e4b3e059322d7af9245))

## [0.14.0](https://github.com/mittolabs/helmy/compare/v0.13.0...v0.14.0) (2026-11-14)


### Features

* **chrome:** use Helmy from Chrome, beside any page ([#64](https://github.com/mittolabs/helmy/issues/64)) ([b8229c7](https://github.com/mittolabs/helmy/commit/b8229c7376720f9a3b6c50df5cf8d21daa986ceb))


### Bug Fixes

* **chat:** messaging a chat from your phone no longer erases its history ([#63](https://github.com/mittolabs/helmy/issues/63)) ([015b4a6](https://github.com/mittolabs/helmy/commit/015b4a6cf2d2ff09ca9eaaf17c9660fc9e1c0c56))

## [0.13.0](https://github.com/mittolabs/helmy/compare/v0.12.0...v0.13.0) (2026-11-14)


### Features

* **chat:** long tasks use far less of your plan ([#59](https://github.com/mittolabs/helmy/issues/59)) ([544f5c2](https://github.com/mittolabs/helmy/commit/544f5c2869cd6c744325e6bdf361f664ef2062ee))
* **connections:** when one connection nears its usage limit, Helmy carries on with another, and the limit message has a Continue button ([#61](https://github.com/mittolabs/helmy/issues/61)) ([d2e19cb](https://github.com/mittolabs/helmy/commit/d2e19cbced42df5943eb138f9cbe0fbf8fe685dd))


### Bug Fixes

* **approvals:** checking what Helmy is about to do uses far less of your plan ([#58](https://github.com/mittolabs/helmy/issues/58)) ([f0f0fcc](https://github.com/mittolabs/helmy/commit/f0f0fcc29993a2dc4707c0d98c4ba82d4312b1c9))

## [0.12.0](https://github.com/mittolabs/helmy/compare/v0.11.0...v0.12.0) (2026-11-14)


### Features

* **chat:** the bar under the message box shows the chat's branch, the lines it changed and what is waiting for you ([#56](https://github.com/mittolabs/helmy/issues/56)) ([70ef348](https://github.com/mittolabs/helmy/commit/70ef348bc0bcdbc432c006d21de3c6ffda9e0786))

## [0.11.0](https://github.com/mittolabs/helmy/compare/v0.10.1...v0.11.0) (2026-11-14)


### Features

* **approvals:** turn on Away and Helmy keeps working while you're gone, and a question you leave unanswered no longer stops the work ([#54](https://github.com/mittolabs/helmy/issues/54)) ([a73c83e](https://github.com/mittolabs/helmy/commit/a73c83e79e22291d758c298d9340f40a792d8e02))

## [0.10.1](https://github.com/mittolabs/helmy/compare/v0.10.0...v0.10.1) (2026-11-13)


### Bug Fixes

* **android:** the Android app can be downloaded again ([#52](https://github.com/mittolabs/helmy/issues/52)) ([2826f1b](https://github.com/mittolabs/helmy/commit/2826f1b1a9697e21fd551e6cd0b5ba2884ed4763))

## [0.10.0](https://github.com/mittolabs/helmy/compare/v0.9.0...v0.10.0) (2026-11-13)


### Features

* **design:** edit any element of a screen, with its layers and an inspector ([#50](https://github.com/mittolabs/helmy/issues/50)) ([36ad594](https://github.com/mittolabs/helmy/commit/36ad594ce7707603cf81ede096c4c4c5bbfa1605))


### Bug Fixes

* **chat:** a step with a long title ends in "…" instead of running past the chat ([#51](https://github.com/mittolabs/helmy/issues/51)) ([0b552cb](https://github.com/mittolabs/helmy/commit/0b552cb9df808917b08ef6444f9446e5ba3f5108))
* **design:** present shows the screen in its window, not an error ([#49](https://github.com/mittolabs/helmy/issues/49)) ([e8947a4](https://github.com/mittolabs/helmy/commit/e8947a4f55529d7c4ead2ba86dd52295271efdc6))
* **site:** the download page offers a release only once its builds are there ([34a5266](https://github.com/mittolabs/helmy/commit/34a5266151c53a2c0028b4e621555402819c08be))


### Performance Improvements

* **site:** helmy.ke's pictures load in a tenth of the data ([#47](https://github.com/mittolabs/helmy/issues/47)) ([6cb8b3f](https://github.com/mittolabs/helmy/commit/6cb8b3f40a4ae24a21d4d5d7da59ed4ef8b6db15))

## [0.9.0](https://github.com/mittolabs/helmy/compare/v0.8.0...v0.9.0) (2026-11-13)


### Features

* **design:** titles on the canvas are picked, moved and resized as in Figma ([7e9ddb7](https://github.com/mittolabs/helmy/commit/7e9ddb7056147ab379e20ec1ff3423188512f1b4))

## [0.8.0](https://github.com/mittolabs/helmy/compare/v0.7.0...v0.8.0) (2026-11-12)


### Features

* **design:** play a screen as Figma does, in Preview or Present ([c76e06f](https://github.com/mittolabs/helmy/commit/c76e06fc2cab18f4a4748f370ffb07843123e8bd))


### Bug Fixes

* **chat:** double-clicking your message to edit it works on a busy Mac ([83c9bbe](https://github.com/mittolabs/helmy/commit/83c9bbe15e5f5632e88a7b7f0a3ac44ab1495d97))

## [0.7.0](https://github.com/mittolabs/helmy/compare/v0.6.0...v0.7.0) (2026-11-12)


### Features

* **design:** each screen previews in a window of its own, and exports alone ([0bc09a1](https://github.com/mittolabs/helmy/commit/0bc09a1762aec17ab089851c57f5abc95b18c621))
* **design:** export a design to Flutter that looks exactly like it ([16fef25](https://github.com/mittolabs/helmy/commit/16fef25e77e4e676483a92a3d7fd86ea1110af7a))


### Bug Fixes

* **chat:** a command that ends after Helmy closes a chat sends nothing more ([7a7a045](https://github.com/mittolabs/helmy/commit/7a7a04549c458bdaaffa4be04dd81c01a10b246c))
* **chats:** naming a chat stops when Helmy closes it ([d954da7](https://github.com/mittolabs/helmy/commit/d954da771d9a91751e2d945529cb07f4fa46cbb8))
* **design:** a screen's zoom button looks like zoom, not expand ([0a36780](https://github.com/mittolabs/helmy/commit/0a367801027bc61ab26796532b70f9dfc053cc80))
* **design:** exporting finishes when a font can't be downloaded ([1f81f07](https://github.com/mittolabs/helmy/commit/1f81f078db1502007c1b3a8c9c94bff2c628c66f))
* **settings:** searching finds every setting, Developer mode included ([c55a3f5](https://github.com/mittolabs/helmy/commit/c55a3f5674aee8eb75c596c730c87666db4c412c))
* **settings:** settings, menus and buttons use the names people know ([574b305](https://github.com/mittolabs/helmy/commit/574b305d67fcdb9189b0080e4ddf180f4254e88d))
* **site:** the changelog shows no raw links, and keeps addresses as written ([3a4a38f](https://github.com/mittolabs/helmy/commit/3a4a38f8637f4e441e6dab0f486e59da4ad7a931))

## [0.6.0](https://github.com/mittolabs/helmy/compare/v0.5.0...v0.6.0) (2026-11-12)


### Features

* **connections:** hover over an answer to see which connection and model wrote it, and why Helmy chose it ([41dbb34](https://github.com/mittolabs/helmy/commit/41dbb34c819d6db3cfec951ca3e09612e79dcf3b))
* **connections:** in Developer mode, choose the connection, model and effort for a chat yourself ([41dbb34](https://github.com/mittolabs/helmy/commit/41dbb34c819d6db3cfec951ca3e09612e79dcf3b))
* **connections:** OpenCode, Cursor, Grok, Antigravity and other connections can ask you questions in the chat, and show work they keep running in the background ([49cbeb2](https://github.com/mittolabs/helmy/commit/49cbeb2a08352ab0ac039277ab2a42efb8748f06))
* **connections:** when a usage limit runs out, the chat tells you Helmy carried on with another connection ([43840ac](https://github.com/mittolabs/helmy/commit/43840ac935efc5cb5c62ea8d49d3b64173d0719b))
* **design:** export a design as a React project, or as web pages, that looks exactly like it ([d526f18](https://github.com/mittolabs/helmy/commit/d526f183a88893091e4bae2a0a657df9756f450a))
* **design:** rename a screen or a title by double-clicking it ([f76b0de](https://github.com/mittolabs/helmy/commit/f76b0de90c45a08fc6c7c8495c2bfeb0cf87ee39))
* **design:** preview any screen on its own and working, in its phone, tablet or window ([f76b0de](https://github.com/mittolabs/helmy/commit/f76b0de90c45a08fc6c7c8495c2bfeb0cf87ee39))
* **design:** the canvas points out anything in a design that won't carry over to an app, and Helmy can fix it for you ([35b5d9b](https://github.com/mittolabs/helmy/commit/35b5d9b1d5d2036a200e7658c8a9d0c9e5bc7458))
* **notifications:** notifications on Windows and Linux ([b7bf91d](https://github.com/mittolabs/helmy/commit/b7bf91d32b9a8502253639c46ea1932c1115d55d))
* **panel:** each chat remembers its side panel (its tabs, its width and where you were on the design canvas), even after a restart ([b2104cf](https://github.com/mittolabs/helmy/commit/b2104cf97c95b4f517dfdf44cb8ed10e6170c52d))
* **panel:** when a chat is three quarters of the way to its limit, a Compact button appears ([b2104cf](https://github.com/mittolabs/helmy/commit/b2104cf97c95b4f517dfdf44cb8ed10e6170c52d))
* **skills:** add several skills from one folder, and bring in the skills already on your computer ([008d1f4](https://github.com/mittolabs/helmy/commit/008d1f47f596a4ab6bae6f657e84ad80779850fd))
* **site:** copy buttons on the install commands, a Star on GitHub button, and terms of use ([703a4ae](https://github.com/mittolabs/helmy/commit/703a4ae8fa51817ec2f5d514ab40a8025f495dfe))


### Bug Fixes

* **chat:** ⌘+ and ⌘− change the text size again, and ⌘0 resets it ([349a19f](https://github.com/mittolabs/helmy/commit/349a19fc35cb77ee621c603054310dbf1bcf4b19))
* **chat:** the / menu shows every command, and the arrow keys move through it ([349a19f](https://github.com/mittolabs/helmy/commit/349a19fc35cb77ee621c603054310dbf1bcf4b19))
* **chat:** a chat that is working shows under Needs you, not below your older and imported chats ([349a19f](https://github.com/mittolabs/helmy/commit/349a19fc35cb77ee621c603054310dbf1bcf4b19))
* **steps:** each step says what it does, not the raw command it ran ([6f6c8d5](https://github.com/mittolabs/helmy/commit/6f6c8d551ff2d0f77f2f48224be6b0adc16314ed))
* **design:** screens and titles on the canvas no longer overlap ([b8e43ff](https://github.com/mittolabs/helmy/commit/b8e43ff91c30008c346134bd1223e48929ac639c))
* **design:** zoomed out, a screen's name no longer covers what is above it ([a142e51](https://github.com/mittolabs/helmy/commit/a142e51ebab1e65bb572bb56ff365850ccd0d0f3))
* **design:** scrolling over a screen moves the canvas, even after you have typed in it ([9491ff4](https://github.com/mittolabs/helmy/commit/9491ff4f898d231dc07b6ac0c8514708fbbcf33c))
* **design:** the canvas's buttons are larger and grouped ([86a5574](https://github.com/mittolabs/helmy/commit/86a557419078588e9b0e69772c6aa5907c0f2fa4))
* **notifications:** notifications come from your system, and only for a chat you are not looking at ([d2872ae](https://github.com/mittolabs/helmy/commit/d2872ae2493b267e5b312247e8561f5b05c34cc3))
* **settings:** Storage and Running show totals, and each program is listed under its own name ([690dd71](https://github.com/mittolabs/helmy/commit/690dd71ffd2c76b57dca324c27fe976d2fd74962))
* **site:** links to helmy.ke show a preview card on X ([7f62ea1](https://github.com/mittolabs/helmy/commit/7f62ea18710827c5fa8d9f2c3b5981401aa62f1e))
* **site:** the GitHub star count no longer shows zero ([19d5e6e](https://github.com/mittolabs/helmy/commit/19d5e6ee04181fb83e354989f537c2bf8add56c0))


## [0.5.0](https://github.com/mittolabs/helmy/compare/v0.4.2...v0.5.0) (2026-11-12)


### Features

* **docs:** getting started and design tutorials ([#24](https://github.com/mittolabs/helmy/issues/24)) ([bee84f7](https://github.com/mittolabs/helmy/commit/bee84f747600b45dd9df99fb75d24a73fefc52a1))

## [0.4.2](https://github.com/mittolabs/helmy/compare/v0.4.1...v0.4.2) (2026-11-12)


### Bug Fixes

* **tour:** the bubble stays in the window, where its buttons can be reached ([#22](https://github.com/mittolabs/helmy/issues/22)) ([f59584b](https://github.com/mittolabs/helmy/commit/f59584bf414699a1443ff8151aefe060d24efe4c))

## [0.4.1](https://github.com/mittolabs/helmy/compare/v0.4.0...v0.4.1) (2026-11-12)


### Bug Fixes

* **chat:** design comments read as written; the mac disk image says what to do ([#20](https://github.com/mittolabs/helmy/issues/20)) ([f143c56](https://github.com/mittolabs/helmy/commit/f143c5622c0f1293d7efee84d5ee5251a488c8e8))

## [0.4.0](https://github.com/mittolabs/helmy/compare/v0.3.2...v0.4.0) (2026-11-12)


### Features

* **connections:** cursor, grok and antigravity, first party like claude code ([#17](https://github.com/mittolabs/helmy/issues/17)) ([4a795f0](https://github.com/mittolabs/helmy/commit/4a795f01acf625bb08b8f22eed1401462c687e15))
* **docs:** tutorials at the top of their pages ([#15](https://github.com/mittolabs/helmy/issues/15)) ([6c7e4b4](https://github.com/mittolabs/helmy/commit/6c7e4b449e9bdc34878a663eff2ec76ebfd90e89))
* **downloads:** installers for every system, and a one-line install ([#18](https://github.com/mittolabs/helmy/issues/18)) ([678a0c0](https://github.com/mittolabs/helmy/commit/678a0c03e3e6ee8babb48e50170e77c2c5acfc6c))
* **site:** count visits, downloads and tutorial plays in our umami ([#19](https://github.com/mittolabs/helmy/issues/19)) ([28b70bc](https://github.com/mittolabs/helmy/commit/28b70bc41207ca17d602a60705004af1540513ca))

## [0.3.2](https://github.com/mittolabs/helmy/compare/v0.3.1...v0.3.2) (2026-11-12)


### Bug Fixes

* **vault:** a caught key never replaces one already kept ([#13](https://github.com/mittolabs/helmy/issues/13)) ([bfb7495](https://github.com/mittolabs/helmy/commit/bfb749545691bb25a2b4e2e4e50f71df68223930))

## [0.3.1](https://github.com/mittolabs/helmy/compare/v0.3.0...v0.3.1) (2026-11-12)


### Bug Fixes

* **steps:** a new folder, a file edited by a script, and a look at the page ([#11](https://github.com/mittolabs/helmy/issues/11)) ([b6750e6](https://github.com/mittolabs/helmy/commit/b6750e6ad527874316a0643952cae58de2b6fc85))
* **steps:** turned-down steps, the vault's steps and program files say what they did ([#9](https://github.com/mittolabs/helmy/issues/9)) ([9f70d60](https://github.com/mittolabs/helmy/commit/9f70d60740e4a487ee1bd1928f8a4672e2d518bf))

## [0.3.0](https://github.com/mittolabs/helmy/compare/v0.2.0...v0.3.0) (2026-11-11)


### Features

* **designs:** review the rendered result before calling it done ([cec9b37](https://github.com/mittolabs/helmy/commit/cec9b3732206732b3817e3e47902cd457adc2c61))
* **docs:** colored code on a dark panel ([bdeea14](https://github.com/mittolabs/helmy/commit/bdeea14e5b8a7b0b176f91c87fc59ee3101c0270))
* **files:** edit files and quoted code inside Helmy ([a1a6c0e](https://github.com/mittolabs/helmy/commit/a1a6c0e976cb0171c45c3d5567d627ccf8302753))
* **onboarding:** start on the free connection, subscriptions by choice ([7b9e163](https://github.com/mittolabs/helmy/commit/7b9e163e7e583c147929cabedc73e4fe0da12496))
* **settings:** one subject per page ([6ca4104](https://github.com/mittolabs/helmy/commit/6ca41049a0e7bdebf896e7501b600f4994711269))
* **site:** a changelog grouped by the part of helmy it touches ([cf1dcef](https://github.com/mittolabs/helmy/commit/cf1dcefc29c3e2aa08e7f8ea31aad72e275ea081))
* **site:** helmy waves and blinks ([d3b744b](https://github.com/mittolabs/helmy/commit/d3b744b4dd24c495433e8efb90bb44f5618fc75f))
* **site:** lead with ending the hop between ai providers ([7e69cfe](https://github.com/mittolabs/helmy/commit/7e69cfe15311e8541a0be3228f280afcc0ea425f))
* **site:** powered by mittolabs above the heading ([#5](https://github.com/mittolabs/helmy/issues/5)) ([b3258dd](https://github.com/mittolabs/helmy/commit/b3258dd2f3c302423b0d83c363f1b59f3e36846a))
* **site:** show helmy at work, from real chats ([feaf8c7](https://github.com/mittolabs/helmy/commit/feaf8c7fe5acb59f6539255d0d94da34628ec435))
* **site:** the phone section shows helmy's real chats ([d036f2d](https://github.com/mittolabs/helmy/commit/d036f2d9074474d49128185d7dcdb485177bace7))
* **skills:** helmy's own skills and tools, given to every connection ([a71dc47](https://github.com/mittolabs/helmy/commit/a71dc4705a9e0ab39cb99fefdc5a570803e1011a))
* **steps:** say what a run of steps did, in words ([e3deb8e](https://github.com/mittolabs/helmy/commit/e3deb8e9041efa5d6e7b0a4bf7e80a2adab2a0a6))


### Bug Fixes

* **approvals:** ask before a connection's app acts on an account ([6da1531](https://github.com/mittolabs/helmy/commit/6da1531fe81c0f6f55941787ab1d8b7433e40c26))
* **approvals:** read a guide in a config folder without asking ([b347ca0](https://github.com/mittolabs/helmy/commit/b347ca044d16cdeb270a70ad6106e8e7a5e0cc78))
* **designs:** keep designs on the canvas, publish only when asked ([864f40b](https://github.com/mittolabs/helmy/commit/864f40b1521308246d8f58477f66a56cf1877f85))
* **phone:** a chat opens even when the mac is newer ([20c58a7](https://github.com/mittolabs/helmy/commit/20c58a759914ed659bd4ed64c86b8c158d7fa686))
* **routing:** skip a connection its own usage report says is spent ([2319116](https://github.com/mittolabs/helmy/commit/2319116654fd94005be4abba718a01d49044ad34))
* **settings:** memory scrolls once, lessons and files on tabs ([f169e74](https://github.com/mittolabs/helmy/commit/f169e74b7110383e6ae222e13b2dd91b73a1c13d))
* **site:** say what is true now the code is public ([3be5a25](https://github.com/mittolabs/helmy/commit/3be5a25461ceeffcff65ef79984484fc43cc2c06))
* **site:** smooth helmy's cut-out edges ([a1225b8](https://github.com/mittolabs/helmy/commit/a1225b81d07aaa5e476f37254ee2eace597c8821))
* **steps:** a commit, a removal and a look for files say so ([#7](https://github.com/mittolabs/helmy/issues/7)) ([d3f992a](https://github.com/mittolabs/helmy/commit/d3f992adc85474a9991efc86f58d3f135f52cd55))
* **steps:** a connection's app reads as the app, not the connection ([e406493](https://github.com/mittolabs/helmy/commit/e406493ff62cf00f7d51f3d641803b9860af8366))
* **steps:** every step says what it did, while the work runs ([#4](https://github.com/mittolabs/helmy/issues/4)) ([48f6f66](https://github.com/mittolabs/helmy/commit/48f6f66cca2b3fed0b5a30e4745ce1a2a24d428e))

## [0.2.0](https://github.com/mittolabs/helmy/compare/v0.1.0...v0.2.0) (2026-11-10)


### Features

* **about:** open source credits in About, version and steps on splash ([5fe72ea](https://github.com/mittolabs/helmy/commit/5fe72ea3e529c80cde451865957b3109ec02573b))
* **answers:** syntax colors in code blocks ([5d0776c](https://github.com/mittolabs/helmy/commit/5d0776cca9b0d97a5380e4bdd90961d17248a593))
* **appearance:** bring in a vs code color theme ([b677a38](https://github.com/mittolabs/helmy/commit/b677a3806768b6cde259d853bc069f9169e3cc4d))
* **appearance:** edit a theme's colors, or make one from helmy's ([ac57481](https://github.com/mittolabs/helmy/commit/ac574811aedc3d487989b917160e1ec6c0043d2c))
* **appearance:** find a color theme on open vsx ([4b7c285](https://github.com/mittolabs/helmy/commit/4b7c285261304b8edb5a2f7affdc1452c5d0eecf))
* **appearance:** fonts, contrast, time format and a full width ([cd0b12d](https://github.com/mittolabs/helmy/commit/cd0b12d72437178c735e87ce4708eebead1f17c7))
* **approvals:** helmy decides what agents may do, and asks only what cannot be undone ([36fafdb](https://github.com/mittolabs/helmy/commit/36fafdbfcacdc3fee1172e21fcff1b3c80c7c88f))
* **attachments:** a click opens an attachment beside the conversation ([c48277a](https://github.com/mittolabs/helmy/commit/c48277ab7ed6e6ca3c9cc92113bfc010ad96ffe3))
* **browser:** fast browser tools for agents, on the page in Preview ([a7a51df](https://github.com/mittolabs/helmy/commit/a7a51df694b40ddd67ee0b5b861b7fed0d5b4f26))
* **changes:** diffs side by side, colors to see them in, spaces hidden ([c7e1c00](https://github.com/mittolabs/helmy/commit/c7e1c0079a55715f33dfe9b669790b19ce19da46))
* **chat-apps:** fit apps above the composer, and open them full screen ([953654c](https://github.com/mittolabs/helmy/commit/953654cb707a08ce1a3fb438c62280947f058de2))
* **chat-apps:** games and things to use in the chat, played by helmy ([b8010bb](https://github.com/mittolabs/helmy/commit/b8010bb58ddc6d2ae9f93acb14e6f8eaa3c32e86))
* **chat:** a message waits for room when every limit is reached ([eda7419](https://github.com/mittolabs/helmy/commit/eda7419c55f98ff559b4f3253362b3e5dad68786))
* **chat:** a tray under the message box, dictation, and talking with helmy ([a6502fb](https://github.com/mittolabs/helmy/commit/a6502fb0d45e554a291ab576a8c98bc466a68816))
* **chat:** comment chips read plainly, the note written in place ([8b485fc](https://github.com/mittolabs/helmy/commit/8b485fcbe4a0df4ff3ea5b576014c8d2fe00ec36))
* **chat:** comment on words in the conversation ([3870eec](https://github.com/mittolabs/helmy/commit/3870eec87f5cc4c93e2692682751ee33f9cb6b88))
* **chat:** files open in a popup only you see, each kind shown its own way ([faeb20a](https://github.com/mittolabs/helmy/commit/faeb20af325c9acad7b59dca1cea38e17fcde8f4))
* **chat:** new chats start in no project unless set otherwise ([3e29312](https://github.com/mittolabs/helmy/commit/3e293127bd0d872289c146db957267f517fd1642))
* **chats:** a new thread is filed into the chat it belongs to ([69e7dc9](https://github.com/mittolabs/helmy/commit/69e7dc95dfebf7f153686987d26aa09dba240918))
* **chats:** an agent looks into its chat's other threads, cheapest first ([d7bbe6d](https://github.com/mittolabs/helmy/commit/d7bbe6d2c935256ce67a5e2dca038c9fb9568577))
* **chats:** briefs and summaries, kept on this Mac and frozen per thread ([92223a3](https://github.com/mittolabs/helmy/commit/92223a31a47b7f8346e1996b1850aadf71fb9812))
* **chats:** call it Done, and show pull requests only where they apply ([a5efaec](https://github.com/mittolabs/helmy/commit/a5efaecaf64d6fd0dde7fe3abe3bb001efa9220b))
* **chats:** each row is a chat, its threads inside it ([1752d8f](https://github.com/mittolabs/helmy/commit/1752d8f1b8c0064d2e6910fd266edcc2178cd3a8))
* **chats:** every thread in a chat, a chat's page, and a measured log ([d6227f9](https://github.com/mittolabs/helmy/commit/d6227f9d46e48c40a596f17435f0dc54aa766f18))
* **chats:** markdown shown as it is typed in the message box ([99e5cd4](https://github.com/mittolabs/helmy/commit/99e5cd42a4286b40685e71ce90853ba0d93baaaf))
* **chats:** name each chat with a topic, icon, title and status line ([ee49fb4](https://github.com/mittolabs/helmy/commit/ee49fb4db31fca583645ded8cb312eb81587931e))
* **chats:** rows are title and summary; topic and facts as chips on hover ([eef7d14](https://github.com/mittolabs/helmy/commit/eef7d1450b40bd5db26d604bb620bdb5dd11280b))
* **chats:** say chat and thread, never session ([42737dd](https://github.com/mittolabs/helmy/commit/42737dd8523e8f07f519ebb860d07bb58ad1df41))
* **chats:** send in the background, drafts, picking, stash, merging, colors ([5735e68](https://github.com/mittolabs/helmy/commit/5735e68318dbd5b293d09bf523fdf39d8ff2adc5))
* **chats:** settle a chat into an inbox ([5de8e79](https://github.com/mittolabs/helmy/commit/5de8e79c07e1250ca6de6ddec15527e75eccb84a))
* **chats:** settle days, open prs kept, snoozes, naming, redirect ([6112a1a](https://github.com/mittolabs/helmy/commit/6112a1aaf79ecf580f2f9df7b89a798d76bf1919))
* **chats:** the changes panel opens by itself once enough has changed ([ca73a3b](https://github.com/mittolabs/helmy/commit/ca73a3b3e3ca099ad92da5e4d0952a6b8656b72e))
* **chats:** the sidebar lists chats, and earlier threads can be grouped ([cbe7a61](https://github.com/mittolabs/helmy/commit/cbe7a616f77aaa79c1096e3c3680a385c1c426a1))
* **chats:** threads message each other, and start new ones ([7e18392](https://github.com/mittolabs/helmy/commit/7e183929fa1e2c2f890da1e8ddf1286f4824ef07))
* **chat:** terminal in the panel, code's tools only where code is ([7593e39](https://github.com/mittolabs/helmy/commit/7593e393907f84f5b260e142ff7f7677da061425))
* **chat:** webhooks into a thread ([b91dabb](https://github.com/mittolabs/helmy/commit/b91dabb52f8a76be11544ba2a0faa60cdea6e239))
* **chat:** what you were writing stays with its thread ([b16f351](https://github.com/mittolabs/helmy/commit/b16f35191233959e4100fd59f5af183e2e8b72fa))
* **chat:** with no chat open, a new one opens ready to type ([1b21c47](https://github.com/mittolabs/helmy/commit/1b21c47799a6b5b3845f48a27ca355faf4072e12))
* **computer-use:** agents see and use this mac from the device panel ([5adb03a](https://github.com/mittolabs/helmy/commit/5adb03a9bd6b3fe3f8a426fb367d07e41becaa1b))
* **connections:** a codex account can share the usual one's conversations ([ab96319](https://github.com/mittolabs/helmy/commit/ab963191aa9d7a7cf8edcb2818e357d8d241ddc7))
* **connections:** a switch turns a connection off without removing it ([380c6c3](https://github.com/mittolabs/helmy/commit/380c6c390fed114b3830ea323924d1cc4fae83af))
* **connections:** accounts are added in settings, from a signed-in folder or the browser ([c63dc55](https://github.com/mittolabs/helmy/commit/c63dc556064457381c9aa3b70f4b354589dedf93))
* **connections:** add another account of claude code or codex ([c3f1634](https://github.com/mittolabs/helmy/commit/c3f163454522dec9e6790c0e39c0982f7a08da3f))
* **connections:** agents that speak acp, added from the registry or a command ([63db035](https://github.com/mittolabs/helmy/commit/63db035ff3ae1f343d78b5233008b01d053d321c))
* **connections:** choose a connection's program by hand, and devices on or off ([677f86f](https://github.com/mittolabs/helmy/commit/677f86f8f135472efe21e567bbf87a0f793b0938))
* **connections:** each connection shown with its own logo ([89d270f](https://github.com/mittolabs/helmy/commit/89d270f7ccb37c6aed1753633b74b26ddf4d938b))
* **connections:** each kind of work goes first to the connection best at it ([ecab027](https://github.com/mittolabs/helmy/commit/ecab027f05946f96c4a983df13b746c8c3c783ad))
* **connections:** versions and updates, one at a time or all ([06f34e7](https://github.com/mittolabs/helmy/commit/06f34e79d6de5b8a0f8715e2f73cc4c13cdf3317))
* **design:** a design canvas beside the chat, its screens live pages ([c74811a](https://github.com/mittolabs/helmy/commit/c74811a401c473f30d9d97e8c2c0f94a0aa827e6))
* **design:** comments on the canvas go to the agent with the message ([98c012d](https://github.com/mittolabs/helmy/commit/98c012d7229e99f1407fd4763049ff2c2db5df78))
* **design:** screens shown in their device, web pages at any width ([e46633a](https://github.com/mittolabs/helmy/commit/e46633ad70fd1f6eeb483c5d90a161527ca9bcce))
* **design:** select, drag, resize and retype on the canvas, saved to the files ([e5bfeec](https://github.com/mittolabs/helmy/commit/e5bfeecbda91f95702aece39df06f55e57988bc8))
* **device:** a device's logs in the Device panel ([e3a8f6d](https://github.com/mittolabs/helmy/commit/e3a8f6d42d352229c0e215e884c9bd59b0eaee18))
* **device:** a device's screen in 3D ([09ba3fb](https://github.com/mittolabs/helmy/commit/09ba3fba58783aa7f5de23a7961b34063844fc97))
* **device:** a live simulator or emulator beside the conversation ([552917c](https://github.com/mittolabs/helmy/commit/552917c1818049dd6420b3531e058af91a8f1129))
* **device:** a live stream, typing from the keyboard, and a terminal tab ([b3275e6](https://github.com/mittolabs/helmy/commit/b3275e6999185e676f9f5bd183a569f3dd01553b))
* **device:** agents read a device's logs ([4fde15c](https://github.com/mittolabs/helmy/commit/4fde15c3bdb80cec89495f6df773b4dd1985a9b7))
* **device:** agents read a device's screen as text and act in batches ([2171e5e](https://github.com/mittolabs/helmy/commit/2171e5e7e352e6c92e108ac0495da71807ae90fb))
* **device:** android screens stream live, and builds carry a number ([18ab12e](https://github.com/mittolabs/helmy/commit/18ab12e6ac2e3ef4b5f0ede41d860e2c142af74e))
* **device:** float the device over the conversation ([6315ba8](https://github.com/mittolabs/helmy/commit/6315ba84bf418bff5143cf3ee4144770fb8cbd79))
* **device:** mark the screen and attach the marks ([5d5e72b](https://github.com/mittolabs/helmy/commit/5d5e72bd96aa308c85ce66105dd1d664ca802584))
* **device:** phones on the cable, by name, first in the list ([17227f1](https://github.com/mittolabs/helmy/commit/17227f107194b5e0dbe71ead891fac2ac4632682))
* **device:** real iPhones, for install, launch and logs ([3f602e2](https://github.com/mittolabs/helmy/commit/3f602e2e46c71381b92155bc6ad353a274d09cab))
* **device:** taps and typing on iOS simulators take milliseconds ([9aa4813](https://github.com/mittolabs/helmy/commit/9aa481367464ff7ecf105b633d87ba5c69b44f25))
* **device:** the device's own settings, for people and agents ([fbddb62](https://github.com/mittolabs/helmy/commit/fbddb62c21c3b8f4d556f52f2ffd0fdf133daee6))
* **device:** the device's screen in a phone's body ([971370b](https://github.com/mittolabs/helmy/commit/971370bc2af9ae520df8827f4a014455270eee8d))
* **files:** a files tab beside the conversation ([b47a832](https://github.com/mittolabs/helmy/commit/b47a8328197ee3e9d1f2ecb91f41549f7ca17db0))
* **general:** notification style, notices inside helmy, and quit on a second press ([f387e2b](https://github.com/mittolabs/helmy/commit/f387e2b5d33cabca3f0924a6cccfd747e8054b09))
* **header:** the folder and the session as a breadcrumb ([e2b0de4](https://github.com/mittolabs/helmy/commit/e2b0de464f4347a1cde78a0f13771dc88bab4b5a))
* **icon:** the mascot's head as the app icon, light and dark ([ae398c5](https://github.com/mittolabs/helmy/commit/ae398c5421ebeb30e7b367e6d9360507dabbde6b))
* **identity:** every connection answers as Helmy ([a1fa421](https://github.com/mittolabs/helmy/commit/a1fa4216dd3bd129c0e5d358ae1453d18fd6ba0a))
* **identity:** what connections say reaches you in Helmy's words ([4069b37](https://github.com/mittolabs/helmy/commit/4069b37cecd95f92538ce1c27a3fdfa4ab0d45aa))
* **import:** bring in conversations from claude code and codex ([518648f](https://github.com/mittolabs/helmy/commit/518648f1a0dd440c51085af526476737fff09545))
* **keyboard:** change the keys of the main commands ([fadcd8f](https://github.com/mittolabs/helmy/commit/fadcd8f3fbf8c730182ddeef3c0d5d135a6163f0))
* **keyboard:** the sidebar's keys can be changed too ([81b2922](https://github.com/mittolabs/helmy/commit/81b2922814c1d73a137ae4728d8be3144b12e4c2))
* **launch:** a splash window while Helmy starts ([74c65d4](https://github.com/mittolabs/helmy/commit/74c65d4faa819ce993fd2e862b871d330da7877e))
* **launch:** the splash stays at least four seconds ([7cbf248](https://github.com/mittolabs/helmy/commit/7cbf248da363e39e30dfdbb1825ab852d6d2d005))
* **launch:** the splash stays at least two seconds ([b326633](https://github.com/mittolabs/helmy/commit/b326633dfe7c6e519b6470334bfaf476c14d7ef8))
* **mac:** helmy does mac actions itself, outside any sandbox ([db0f7c0](https://github.com/mittolabs/helmy/commit/db0f7c0815cff34914be7744655ba27e751456d2))
* **maintenance:** chats carry on after a restart, and what helmy is running ([d67e12a](https://github.com/mittolabs/helmy/commit/d67e12a8033b5c9b077521ea0b613426e0b38b82))
* **maintenance:** old leftovers tidied once a day, never one a chat shows ([c000d8b](https://github.com/mittolabs/helmy/commit/c000d8b25f065464ca95e77dd79e818ea5010b3f))
* **mascot:** master artwork for the icon, faces and poses ([298fc06](https://github.com/mittolabs/helmy/commit/298fc0690c9ddf41a969948f48947c482f3b7680))
* **memory:** helmy learns across projects how to deliver for the person ([ef4f4dc](https://github.com/mittolabs/helmy/commit/ef4f4dccd54157ee11e002a924d2de2134d47a48))
* **navigation:** back and forward buttons beside helmy's name ([84fec19](https://github.com/mittolabs/helmy/commit/84fec192b6d0b0d62d5cb7c8741c54295fef132e))
* **onboarding:** a first-run tour, helmy pointing out six parts of the window ([7000fa0](https://github.com/mittolabs/helmy/commit/7000fa00daf59788e842cf072640b585cdd7087f))
* **onboarding:** a first-run window of steps; add and remove connections ([cc8d7de](https://github.com/mittolabs/helmy/commit/cc8d7de382db5743ebf3bca322402d9b24e2962e))
* **onboarding:** edit a found connection: its name, account and program ([c97455f](https://github.com/mittolabs/helmy/commit/c97455f16bd772927ff9095f76778b38bfe00693))
* **onboarding:** first-run window, and connections added in a dialog ([5a00b9b](https://github.com/mittolabs/helmy/commit/5a00b9b8349e0db756b4a66ebed13efffba54d8a))
* **onboarding:** found connections are switched on, said so, and can be left out ([21d7e6d](https://github.com/mittolabs/helmy/commit/21d7e6d3891a375a7658a3ea8eab6e70cbfec9f9))
* **onboarding:** helmy holds what each tour stop is about ([ada3417](https://github.com/mittolabs/helmy/commit/ada3417d41d8617f9753e8557c596fc341084db1))
* **onboarding:** helmy's own pose at every tour stop ([369b79c](https://github.com/mittolabs/helmy/commit/369b79c724d8b697e8c6655eaef08c4261f618c5))
* **onboarding:** opencode's free models set up when nothing else can answer ([fbc88d4](https://github.com/mittolabs/helmy/commit/fbc88d4767e248e8c22f40a0c32dfc244fbb6232))
* **palette:** actions for the open session, and the keys it answers to ([b88cc40](https://github.com/mittolabs/helmy/commit/b88cc402890c950d95c052171c7ea95aef86aa60))
* **panels:** expand a side panel over the page ([492cf02](https://github.com/mittolabs/helmy/commit/492cf02f0e96c2b57295cdd8223c57a917553704))
* **panels:** tabs beside the conversation, and quieter answers ([58e0837](https://github.com/mittolabs/helmy/commit/58e08373d5705a8d4f770ffa0d12a3c6d1aedadf))
* **parity:** usage windows, in-app notes, dev servers, true black ([f37846b](https://github.com/mittolabs/helmy/commit/f37846bd837114c15085d8c7e6ec5706115cea54))
* **phone:** a chat's design on the phone, to hold in the hand ([ddf3554](https://github.com/mittolabs/helmy/commit/ddf35540ef92fc2664ed1498e3138c4f6acaaaaf))
* **phone:** each phone pairs with a key of its own, and is unpaired alone ([58ccf38](https://github.com/mittolabs/helmy/commit/58ccf38d144e42901b0708067202caef2e96ec1f))
* **phone:** keys, shortcuts and full screen for the mac's screen ([34bd48b](https://github.com/mittolabs/helmy/commit/34bd48b96314deb32b80e556d497312d625c110d))
* **phone:** pictures in a chat show on the phone ([555bf46](https://github.com/mittolabs/helmy/commit/555bf4689bd0ed6d5f65d78de22bf7d85928c03d))
* **phone:** see and use the mac's screen from a paired phone ([f77372c](https://github.com/mittolabs/helmy/commit/f77372c6abc72a449ca117f67752a398d9263b71))
* **phone:** the phone is helmy, drawn with the mac's own chat ([ee77e3a](https://github.com/mittolabs/helmy/commit/ee77e3a7a82134dfb35a3f5c16461a002ef9ad03))
* **preview:** an address to type, and the page's tools in a menu ([9c9b108](https://github.com/mittolabs/helmy/commit/9c9b1085506d80b166a5d0917dee9d76c3efa4fd))
* **preview:** device sizes, a loading line, and chromium that recovers ([6eee70d](https://github.com/mittolabs/helmy/commit/6eee70d8d8ce7fcbcaefb5dba26f292eabecfa34))
* **preview:** draw pages with an installed Chromium browser ([794b1f1](https://github.com/mittolabs/helmy/commit/794b1f1945154f4c85042daeac999238a408d48f))
* **preview:** grips to drag the device frame to any size ([15215ee](https://github.com/mittolabs/helmy/commit/15215eee6ff300cb8d59a3d64c3141e9caf1b656))
* **preview:** mark up the page for the agent ([7b8fe36](https://github.com/mittolabs/helmy/commit/7b8fe363ca8218e2e2441aabc757bbeac87fb0a0))
* **preview:** notes typed on the page, and hairlines as the theme draws them ([ff04113](https://github.com/mittolabs/helmy/commit/ff041130c6416702a36fcc6cfebd02b4647ccf86))
* **preview:** opening zoom and appearance, search engine, links, browser per project ([430cecb](https://github.com/mittolabs/helmy/commit/430cecbf9b3298e268fe45ceaa7c18505e5735e6))
* **preview:** profiles for the chromium preview, each with its own sign-ins ([f0b8a26](https://github.com/mittolabs/helmy/commit/f0b8a2694149d03efaf2d90f84b6628442843e71))
* **preview:** zoom for chromium pages too ([09ffc94](https://github.com/mittolabs/helmy/commit/09ffc94ced3e1139225517d75c3b648f44b95b33))
* **problems:** every problem shows its cause and its fix ([5676691](https://github.com/mittolabs/helmy/commit/56766916f865a6c73d52657ce300ee5779ba93ca))
* **projects:** an emoji and a pin for each project ([3523511](https://github.com/mittolabs/helmy/commit/352351192396234de03dff2ddfa5829f7514363c))
* **projects:** branch names, copies from the remote, copy folder, tidy ([3bc8582](https://github.com/mittolabs/helmy/commit/3bc8582c96161e3d0207e0000aee89dd6c658025))
* **projects:** commit and pr writing style, one-column changes, files open ([19e58ed](https://github.com/mittolabs/helmy/commit/19e58edce155d36002b88ad375b7d775201c361c))
* **projects:** run a project's actions and open it in your editor ([d11c7e1](https://github.com/mittolabs/helmy/commit/d11c7e17123a8664be4b36c2d242c26249344895))
* **pull-requests:** a guide to review a pull request by ([b242915](https://github.com/mittolabs/helmy/commit/b2429156f03a93535985ef9762cf502238f3c8d7))
* **pulls:** every project's open pull requests in one list ([63ef82c](https://github.com/mittolabs/helmy/commit/63ef82c157f62d934569a10e6be003c1406acee2))
* **remote:** a phone app that is a remote for Helmy on the Mac ([39a48bc](https://github.com/mittolabs/helmy/commit/39a48bc08625ecd1e000e9774b60cf7eedc1a217))
* **routing:** background work goes to the free connection first ([ace2526](https://github.com/mittolabs/helmy/commit/ace25263e8779081be67cedebf2e62f72a9f53ec))
* **routing:** threads stay where their cache is, and move as a hand-off ([a8b0b87](https://github.com/mittolabs/helmy/commit/a8b0b8708ba14a1b2e19bf1df4eb20449a0e5dba))
* **schedule:** chosen days of the week, and a webhook's latest deliveries ([cf35d77](https://github.com/mittolabs/helmy/commit/cf35d779a880cb82950d279613501e4bd3d73c3e))
* **schedule:** each run of a task in a copy of its own ([c384554](https://github.com/mittolabs/helmy/commit/c384554fe7bf9d04acbdd5c1068af85f7b78f12c))
* **schedule:** webhook signatures checked with a signing secret ([ccef19c](https://github.com/mittolabs/helmy/commit/ccef19c1680dc2b7738c6de2b1e14cc0cd16802c))
* **sessions:** fork a conversation from any answer ([b1a28a1](https://github.com/mittolabs/helmy/commit/b1a28a13bdbb1022295a188d0986c20dc1377d9d))
* **sessions:** side chats, a question asked beside a session ([f9a59d3](https://github.com/mittolabs/helmy/commit/f9a59d348b25f3f7bf7d362a0e73dcad9562e79f))
* **sessions:** start without a project ([a45608c](https://github.com/mittolabs/helmy/commit/a45608c18935278c18d26f8b3c5dec04bcbb94b2))
* **settings:** a sheet over the app, grouped, with search ([9494a51](https://github.com/mittolabs/helmy/commit/9494a51d7656b9f4b4455c84f1da23642d137dd0))
* **settings:** about and archive pages ([adfddf5](https://github.com/mittolabs/helmy/commit/adfddf5cf9f9ee0e3eb5a8e6b388c551c316357f))
* **settings:** colors and accents as cards and orbs; diagonal expand ([09b798f](https://github.com/mittolabs/helmy/commit/09b798fb731f8b6ec93d7fed3bfaaa8fc97b6153))
* **settings:** connections as a list beside the chosen one's details ([05ac0a6](https://github.com/mittolabs/helmy/commit/05ac0a698f76552395c025f79899f3b3eb5463e4))
* **settings:** duotone section icons, and a polish pass ([e6c30a1](https://github.com/mittolabs/helmy/commit/e6c30a18f3ba5bb3a834445ea63840d0e50a5eec))
* **settings:** restore the defaults, all at once or one by one ([31fa4b3](https://github.com/mittolabs/helmy/commit/31fa4b3dc53f73925d605156381bce59e13b74a5))
* **settings:** search the T3 way, results beside the page that follows them ([b41473a](https://github.com/mittolabs/helmy/commit/b41473a168ec3ec03c4fc3f76f28fb7d1a95f1e6))
* **settings:** settings grouped in cards with hairlines ([87bd715](https://github.com/mittolabs/helmy/commit/87bd71523c53d67f79634e46925a6b429f9db589))
* **settings:** theme as pictures of the app; room in the title row ([a40121f](https://github.com/mittolabs/helmy/commit/a40121f14072a96020d047b318ec4d3c2f4d5f46))
* show things inside helmy, on any window and platform ([3bdd431](https://github.com/mittolabs/helmy/commit/3bdd4317255bf6caaada739b0ab032e865fad089))
* **sidebar:** rows with their project, what they do, and changes ([c8c3460](https://github.com/mittolabs/helmy/commit/c8c346048f91aa27b296d22281ecc5a443171c10))
* **site:** a download page built from the latest release ([d5661bd](https://github.com/mittolabs/helmy/commit/d5661bdb1eb5de476085e509572139bc9d234aa4))
* **site:** helmy's site and docs, built as static pages ([b19b0ee](https://github.com/mittolabs/helmy/commit/b19b0ee78f582031e4de56bca3ab48398dedc39f))
* **site:** open source in place of pricing, and no rules ([8135b0b](https://github.com/mittolabs/helmy/commit/8135b0bc92f27862fd4f802dfeedf82b03fdbc3b))
* **site:** plainer copy, sharper helmy, hero blends into the nav ([4580fd0](https://github.com/mittolabs/helmy/commit/4580fd093ca033e6331a606e80167b8106997675))
* **snapshots:** a sound and a flash when taken, and try it in settings ([0852963](https://github.com/mittolabs/helmy/commit/085296304847d2f33c2bb4386b9023c460e94b67))
* **snapshots:** another shortcut for a snapshot, beside both shift keys ([899ede6](https://github.com/mittolabs/helmy/commit/899ede6f1a62c536c45a61b807b61aa2a852fce9))
* **snapshots:** any app's window, into the message being written ([169afba](https://github.com/mittolabs/helmy/commit/169afba2a1af576d2e0b7b1a42bb3144fd4d6a52))
* **splash:** powered by Mittolabs, and the notice, at its foot ([ac14a53](https://github.com/mittolabs/helmy/commit/ac14a53eeb7f3de1d00d8fff224786f33dd319ab))
* **steps:** copy a step's input, its output, or the whole step as JSON ([9df5753](https://github.com/mittolabs/helmy/commit/9df5753a4af9b7fc5f89343e9a45f1dff9b52449))
* **terminal:** a terminal under the conversation, as an editor has ([985a0c6](https://github.com/mittolabs/helmy/commit/985a0c6e1d320102d45af17e6b8f8f431593ed43))
* the macOS app ([c1394d3](https://github.com/mittolabs/helmy/commit/c1394d34228bd46e91b9bfde85e2b0e296bde343))
* **vault:** secrets kept in HashiCorp Vault, fetched only when used ([b7ed8dd](https://github.com/mittolabs/helmy/commit/b7ed8dda0337daaff3b8e4e2aba1265e9d6ffa90))
* **vault:** secrets the assistant uses by name and never sees ([ceec913](https://github.com/mittolabs/helmy/commit/ceec91383d35d9d6de11881874f141f32a00b728))
* watch videos, ship pull requests, set up without a terminal ([4d1795b](https://github.com/mittolabs/helmy/commit/4d1795be2b7f3e0970c1219a3dfeb2dd7d77c626))
* **window:** back and forward beside the sidebar button when it is hidden ([ad524fc](https://github.com/mittolabs/helmy/commit/ad524fc01300c0bf0b1664eebb5cfc65fb762f71))
* **windows:** drag a tab out to its own window, and back onto helmy ([6a877a6](https://github.com/mittolabs/helmy/commit/6a877a63335f9999905fd6828f880b1438eaacf3))
* **windows:** every window flutter's own, so tabs can have windows ([676745c](https://github.com/mittolabs/helmy/commit/676745cdb6a6fcf412a5d9a4df16e95bb79959c2))
* **windows:** move any panel tab into a window of its own, and back ([46e4d52](https://github.com/mittolabs/helmy/commit/46e4d5226bc00428ee1d7b56839a9e5d59595445))
* **windows:** tab windows open where the last of their kind was ([ae01cc5](https://github.com/mittolabs/helmy/commit/ae01cc510fdf05240df2e274988111d51365bd72))
* **window:** taller title bar, back and forward beside the window buttons ([4ba93e5](https://github.com/mittolabs/helmy/commit/4ba93e5c1a534964736d045e852f57bfd1e26b24))
* **worktrees:** copies kept tidy, started fresh, branches kept current ([8d3eaaf](https://github.com/mittolabs/helmy/commit/8d3eaafbf72d9d7fe366866a5cb7056697032663))


### Bug Fixes

* **about:** credits leave the app for the site, open steps point down ([4cc615e](https://github.com/mittolabs/helmy/commit/4cc615ecccbfcab69611a198f31e11042ae26058))
* **appearance:** theme buttons wrap on a narrow window ([7b147a3](https://github.com/mittolabs/helmy/commit/7b147a327e9aa783f188ed3a07e103927b33357c))
* **app:** helmy opens when the window plugin does not answer ([439720a](https://github.com/mittolabs/helmy/commit/439720a94d5d3980ae15888cdf74fa9df0ce8bb8))
* **approvals:** drop the last of the old permission levels ([868f0b0](https://github.com/mittolabs/helmy/commit/868f0b02bd971919b0aeb82ee08b27d0519de1f3))
* **browser:** sites see Safari, and browser_open waits for the new page ([df50702](https://github.com/mittolabs/helmy/commit/df5070248e9b87dbc5083df003c0c669489ddfcc))
* **browser:** the agent's instructions name the panel, not Preview ([2a54a91](https://github.com/mittolabs/helmy/commit/2a54a915a588c7871c6367a14d5b6548d72d5b59))
* **build:** the build number reaches the build ([6b57617](https://github.com/mittolabs/helmy/commit/6b57617de9a367cca2199ec6935312df43a1f775))
* **chat-apps:** moves and helmy's answers stay in the game, not the chat ([78cdc25](https://github.com/mittolabs/helmy/commit/78cdc250228ccea200546ecfc3df1a3a13f2bdee))
* **chat:** a right-click on chosen words opens the menu ([27a1f04](https://github.com/mittolabs/helmy/commit/27a1f04a809d7c4c5b1ef626a8a820eb14e59f5a))
* **chat:** an agent's file changes show as a diff, and the rule reads plainly ([31fc6e1](https://github.com/mittolabs/helmy/commit/31fc6e1a9d50942ea05a69e490a78a1fd8369ab1))
* **chats:** a new chat with nothing in it stays out of the list ([025a4c3](https://github.com/mittolabs/helmy/commit/025a4c3935a989978f114bbf6f13901d4e95ef43))
* **chats:** a sent message stays in view when working shows first ([343be53](https://github.com/mittolabs/helmy/commit/343be539107bfe9aa604f1116002310f97a186c0))
* **composer:** dictation that started no longer reads as unavailable ([10ea9e9](https://github.com/mittolabs/helmy/commit/10ea9e94f861ba55b46e1a35412b8833f003a018))
* **design:** the canvas's keys reach it, and undo has a button ([92c983f](https://github.com/mittolabs/helmy/commit/92c983f6625be097daba9be8bb09839564e6f907))
* **device:** android emulators that are not running are listed, and start ([545870c](https://github.com/mittolabs/helmy/commit/545870c2b1a9596ad4917d07792a77110f02dbc5))
* **dialogs:** answers are compact, ashlar's small button size ([bd0993f](https://github.com/mittolabs/helmy/commit/bd0993fd1f614735cc96df53108ac0a81f2447e3))
* **panels:** web pages draw again after their tab changes window ([6b7161c](https://github.com/mittolabs/helmy/commit/6b7161c4527069a10b8a88ec31a251c8ae036914))
* **phone:** approvals waiting on the mac can be answered from the phone ([6256143](https://github.com/mittolabs/helmy/commit/6256143e9365daeb5a7e02634f76b16e948b18ba))
* **phone:** helmy opens when no pairing code is waiting ([5f7a4d0](https://github.com/mittolabs/helmy/commit/5f7a4d0e7ede5c60726da7cffe7a8e38becbaefb))
* **phone:** screens rise above the keyboard, and an iphone is named so ([569fddc](https://github.com/mittolabs/helmy/commit/569fddc0d8615d67e679b9bdcba97bbd4f729769))
* **phone:** the drawer's chats are plain, as the mac's sidebar has them ([cdd1ccb](https://github.com/mittolabs/helmy/commit/cdd1ccb3c2acef5537a68227da4ed4abd877011b))
* **phone:** the keyboard goes away with a tap on empty space, everywhere ([5767714](https://github.com/mittolabs/helmy/commit/576771437175914d584b380400bbd85ae59c618d))
* **phone:** the keyboard goes away, and helmy stays above it ([231cad9](https://github.com/mittolabs/helmy/commit/231cad9f79fe1953122f0e3c9048164ce246e3f5))
* **phone:** the phone app has helmy's icon, light and dark, as the mac's ([4012718](https://github.com/mittolabs/helmy/commit/4012718132294f27ea7bf3f69a0ee363ae010911))
* **preview:** a refused passkey says why and how to sign in instead ([317a487](https://github.com/mittolabs/helmy/commit/317a487f98f79f0664fb9e15c71b4030b44afe8c))
* **preview:** light and dark switch at once, and quieter scrollbars ([7106f04](https://github.com/mittolabs/helmy/commit/7106f04f014f872c09d66796588b7ee968e1ab67))
* **preview:** sharp chromium pages, edges you can grab, plainer words ([0ca5f05](https://github.com/mittolabs/helmy/commit/0ca5f052919c14e7e2beca437abd5731f1f07c24))
* **preview:** the page's light or dark mode shows checked in its menu ([203ec46](https://github.com/mittolabs/helmy/commit/203ec465177281412502a4c9531a1ad0218cc975))
* **routing:** a registry agent answers everything when it is the only one on ([7193ccf](https://github.com/mittolabs/helmy/commit/7193ccfdcc7c6cc38dbe6ed25030f1068f0cf482))
* **routing:** take back an unfinished file committed by mistake ([4be156d](https://github.com/mittolabs/helmy/commit/4be156d065fac27e093ca10253e35fa6d0b326ea))
* **settings:** a check under way no longer undoes an update ([ac483d6](https://github.com/mittolabs/helmy/commit/ac483d66ccc8caded8492ffc3dd2bea40e3b60f1))
* **settings:** add a connection wraps rather than overflows at large text ([c29b5d0](https://github.com/mittolabs/helmy/commit/c29b5d09d18e1381c1ce86972fb9473759dd77fe))
* **settings:** add only offers what can be added; archive lists again ([16ae29b](https://github.com/mittolabs/helmy/commit/16ae29b67851eb3fc7238b400ee068a5d32ed947))
* **settings:** connections page blank with usage bars; leftover hidden browsers stopped ([ca490a7](https://github.com/mittolabs/helmy/commit/ca490a70e7fe46e55c4b5f4ea5f4c2da024092e3))
* **settings:** one card per group, true words, nothing to choose said ([59ee34d](https://github.com/mittolabs/helmy/commit/59ee34d1250edb4b8a168ae27d7056f385cecc84))
* **sidebar:** a row's line shows once its conversation is read ([cfe03b6](https://github.com/mittolabs/helmy/commit/cfe03b6aaed811f9f352624a446cb61bc9d32574))
* **site:** drop the hand-written captions round helmy ([3ac7856](https://github.com/mittolabs/helmy/commit/3ac7856a9df8628d9fa5fa28ee75c95ea26c55ab))
* **site:** fill the nav in once the page scrolls ([f071c2a](https://github.com/mittolabs/helmy/commit/f071c2a074c837536aba9bae9f9383ca670c11e6))
* **site:** round the mac frame to the screenshot's own corners ([0d91ce5](https://github.com/mittolabs/helmy/commit/0d91ce5fb46ba0d6a319fc959db5fde1159f5b1b))
* **window:** a slightly lower title bar, everything on one line ([e1aa6d6](https://github.com/mittolabs/helmy/commit/e1aa6d64487fc033a22989bfc5fcc8cf63381898))
* **window:** one icon size on the title line, and room on narrow windows ([e8c8147](https://github.com/mittolabs/helmy/commit/e8c8147b695093022cb61c33f5924c967339cd45))
* **windows:** helmy opens on linux, in one ordinary window ([d5e153d](https://github.com/mittolabs/helmy/commit/d5e153d429b84cc417cb93fcafc395b351c8981b))

## Changelog

Written by release-please from the commits on main.
