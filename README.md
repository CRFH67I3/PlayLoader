<p align="center">
  <img src="https://raw.githubusercontent.com/PlaygroundLoader/assets/refs/heads/main/logo.svg" width="128" height="128" style="border-radius: 22%;" alt="PlayLoader">
</p>

<h1 align="center">PlayLoader</h1>
<p align="center">Sideloading through a Swift Playgrounds app!</p>

<div align="center">
  <a href="https://github.com/PlayLoader/PlayLoader/releases/latest">
    <img src="https://img.shields.io/github/v/release/PlayLoader/PlayLoader?style=for-the-badge&label=release"/>
  </a>
  <a href="https://github.com/PlayLoader/PlayLoader/releases">
    <img src="https://img.shields.io/github/downloads/PlayLoader/PlayLoader/total?style=for-the-badge"/>
  </a>
  <a href="https://github.com/PlayLoader/PlayLoader/actions/workflows/build-and-package.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/PlayLoader/PlayLoader/build-and-package.yml?branch=main&style=for-the-badge&label=build"/>
  </a>
  <a href="https://github.com/PlayLoader/PlayLoader/blob/main/LICENSE">
    <img src="https://img.shields.io/github/license/PlayLoader/PlayLoader?style=for-the-badge"/>
  </a>
  <br>
  <a href="https://www.apple.com/ipados/">
    <img src="https://img.shields.io/badge/iPadOS-18%2B-black?style=for-the-badge&logo=apple"/>
  </a>
  <a href="https://github.com/PlayLoader/PlayLoader/stargazers">
    <img src="https://img.shields.io/github/stars/PlayLoader/PlayLoader?style=for-the-badge"/>
  </a>
  <a href="https://discord.gg/aw22kGBmmC">
    <img src="https://img.shields.io/discord/1580066012450000948?style=for-the-badge&logo=discord&color=5865F2"/>
  </a>
  <a href="https://playloader.app">
    <img src="https://img.shields.io/badge/website-.app-30b0c7?style=for-the-badge"/>
  </a>
</div>

<p align="center">
  <img src="https://repobeats.axiom.co/api/embed/b13634a731d10589a6473b7ce35e0f8e0dfa91b5.svg" alt="Repobeats analytics">
</p>


## What is this?

PlayLoader is a fully on device sideloader that can install any .ipa file or directly install [SideStore](https://sidestore.io) on your iPad or on another iPhone or iPad. It takes advantage of Swift Playgrounds' ability to run code on-device to handle the installation process without needing a Mac or PC.

## Requirements

- An iPad with Swift Playgrounds
- To install on the same iPad: iPadOS 27 or later (older versions need a pairing file made on a computer)
- To install on another iPhone or iPad: iPadOS 18 or later on this iPad and iOS 27 or later on the other device

⚠️ On some devices (namely A12Z and A13 Bionic chips), PlayLoader will show a black screen and not build, and neither would any Playground. **This is an Apple issue,** and we can't do much about it until they decide to fix this issue. **Please do not make an issue post about it, as it will probably be closed without warning!**

## How did we do this?

Swift Playgrounds can build and run real apps right on an iPad, but only from Swift source code. It can't link prebuilt libraries, build Rust or C/C++ code (which is what EM Proxy + more is written in), or use C headers. Almost every tool that installs apps without a computer is built on exactly those, so we rewrote the parts we needed in Swift! (this was very hard :3) Our rewrites do still need refactoring, and we're working on them whenever we can.

| What SideStore and others use | Why it can't run in Swift Playgrounds | What PlayLoader uses instead |
| --- | --- | --- |
| em_proxy (Rust) | Ships as a prebuilt framework | [PlayProxy](https://github.com/PlayLoader/PlayProxy), a WireGuard loopback in Swift. CryptoKit has no BLAKE2s, so we wrote that too |
| minimuxer / idevice (Rust), libimobiledevice (C) | Rust and C can't be built | [swift-rsd](https://github.com/IntelRyzenYT/swift-rsd): Apple's remote pairing, the encrypted device tunnel and a small TCP/IP stack, all in Swift |
| AltSign (Objective-C/C++), Rust anisette clients | Not Swift, and need prebuilt libraries | [StosSign](https://github.com/stossy11/StosSign) (by [stossy11](https://github.com/stossy11)): Apple ID sign-in, anisette and Apple's developer services in Swift |
| zsign / ldid (C++) | C++ can't be built | [StosSign](https://github.com/stossy11/StosSign)'s code signer, written in Swift |
| ZIP and device-service libraries | Extra C or prebuilt dependencies | [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) for unzipping apps, and [swift-rsd](https://github.com/IntelRyzenYT/swift-rsd)'s Swift clients for the device's upload and install services |


## How to use

1. Download the swift package from [Releases](https://github.com/PlayLoader/PlayLoader/releases)
2. [Download WireGuard](https://apps.apple.com/us/app/wireguard/id1441195209) and the [SideStore .conf file](https://github.com/SideStore/SideStore/releases/download/0.1.1/SideStore.conf) (required for sign in and SideStore installation)
3. Import the .conf file into WireGuard and start the VPN
4. Open the app in Swift Playgrounds
5. Run the app to install your app
6. Follow the on-screen instructions

## Credits

- [SideStore](https://sidestore.io) the app store this project installs
- [Swift Playgrounds](https://www.apple.com/swift/playgrounds/)  Apple's Swift compiler the app runs in
- [stossy11](https://github.com/stossy11) StosSign

## Star History

<a href="https://star-history.com/#PlayLoader/PlayLoader&Date">
  <img src="https://api.star-history.com/svg?repos=PlayLoader/PlayLoader&type=Date" alt="Star history" width="600">
</a>

## License

This project is licensed under the [GNU Affero General Public License v3.0](LICENSE).
