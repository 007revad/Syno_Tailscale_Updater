# <img src="images/icon.png" width="40"> Syno Tailscale Updater

<a href="https://github.com/007revad/Syno_Tailscale_Updater/releases"><img src="https://img.shields.io/github/release/007revad/Syno_Tailscale_Updater.svg"></a>
[![Github Releases](https://img.shields.io/github/downloads/007revad/Syno_Tailscale_Updater/total.svg)](https://github.com/007revad/Syno_Tailscale_Updater/releases)
![Badge](https://hitscounter.dev/api/hit?url=https%3A%2F%2Fgithub.com%2F007revad%2FSyno_Tailscale_Updater&label=Visitors&icon=github&color=%23198754&message=&style=flat&tz=Australia%2FSydney)
[![Donate](https://img.shields.io/badge/Donate-PayPal-green.svg)](https://www.paypal.com/paypalme/007revad)
[![](https://img.shields.io/static/v1?label=Sponsor&message=%E2%9D%A4&logo=GitHub&color=%23fe8e86)](https://github.com/sponsors/007revad)
<!--- [![committers.top badge](https://user-badge.committers.top/australia/007revad.svg)](https://user-badge.committers.top/australia/007revad) --->

### Description

Synology package that updates Tailscale updated to the latest release.


Keeps the Synology **Tailscale** package current. When you install or update Tailscale Updater it runs Tailscale's own `tailscale update --yes`, which downloads the latest official spk from pkgs.tailscale.com, checks its signature and installs it, so Package Center shows the new version.

Tailscale Updater's version number mirrors Tailscale's (Tailscale `1.106.6` = Tailscale Updater `1.106.6-1`). When Tailscale releases a new version a new Tailscale Updater is published, and DSM tells you it's available (and emails you if you have email notifications enabled).

Tailscale is not modified, copied or mirrored. Tailscale Updater downloads it directly from Tailscale.

## Requirements

- The **Tailscale** package must be installed. Package Center will offer to install it first if it isn't.
- DSM 7.0 or later, or DSM 6.0.1-7445 or later (Tailscale's own minimum for DSM 6).

### How to install the package

There are 2 ways to install the package:

**Directly from Package Center**

1. Add [007revad Synology Package Source](https://github.com/007revad/Synology_package_source) to package Center.
2. Click on the Community section in Package Center and install the package.

<p align="center"><kbd><img src="/images/pkg_center.png"></kbd></p>

**Or download the package and install it manually**
1. Download the latest version .spk file from https://github.com/007revad/Syno_Tailscale_Updater/releases and save it to your Synology.
2. In Package Center click on Manual Install.
3. Browse to where you downloaded the .spk file.
4. Select the .spk file and click Next.

**Note:** If you connect to your NAS over Tailscale, your connection may drop for a moment while Tailscale restarts. The update still completes.

<br>

### Screenshots

<!--- <p align="center">Description of image 1 goes here</p> --->
<p align="center"><kbd><img src="/images/installed1.png"></kbd></p>

<br>

<!--- <p align="center">Description of image 2 goes here</p> --->
<p align="center"><kbd><img src="/images/installed2.png"></kbd></p>

<br>

<!--- <p align="center">Description of image 2 goes here</p> --->
<p align="center"><kbd><img src="/images/installed3.png"></kbd></p>
