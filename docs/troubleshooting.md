# Troubleshooting

Fixes for problems seen on machines set up with these dotfiles. Most are about the hardware or GNOME, not the
scripts; `make doctor` is the first thing to run for anything the installer set up.

## A Flatpak App Does Not Start

If an app fails after an interrupted update or a full disk, check and fix the Flatpak installation:

```bash
sudo flatpak repair
```

## The Browser Does Not See the Electronic ID Card

IDplug Manager shows the card's certificates, but the browsers only see them through the module that
[`scripts/components/idplug.sh`](../scripts/components/idplug.sh) adds for them; `make doctor` checks it for both. For
Chrome, with the card in the reader, check that the module is in `~/.pki/nssdb` and lists the card's tokens:

```bash
modutil -dbdir sql:$HOME/.pki/nssdb -list "IDEMIA IDPlug"
```

In Firefox, open **Settings > Privacy & Security > Security Devices**: "IDEMIA IDPlug" should be there, with the
card's tokens under it. Because of the policy that adds it, Firefox shows "Your browser is being managed by your
organization" in its settings.

If either is missing, run `bash scripts/components/idplug.sh install`. Then quit the browser completely and start it
again.

When a site asks for a certificate, choose the one ending in "(Autentificare)", from the **PKI Application** token,
and enter the card's 4-digit User PIN; the other two tokens are for signing. The card locks after a few wrong PINs.

If hub.mai.gov.ro answers "A apărut o eroare la autentificare, cod eroare: …" after you choose the certificate and
enter the PIN, the browser did send the certificate: the code changes on every attempt and does not say what went
wrong. Quit the browser completely and try again later. If it keeps failing, write to suport.hub@mai.gov.ro with the
code and screenshots.

## Login Screen Uses the Wrong Monitor Layout

GNOME has no setting for the login screen layout
([upstream issue](https://gitlab.gnome.org/GNOME/gnome-control-center/-/issues/2185)). Copy your own monitor
configuration to it instead:

```bash
sudo cp ~/.config/monitors.xml /var/lib/gdm3/seat0/config/
sudo chown gdm:gdm /var/lib/gdm3/seat0/config/monitors.xml
```

## Screen Brightness

Try these in order. For the first two, edit `/etc/default/grub` (e.g. `sudo nano /etc/default/grub`), change the
`GRUB_CMDLINE_LINUX_DEFAULT` line as shown, then run `sudo update-grub` and reboot.

1. **Brightness controls missing after a fresh install**:

   ```
   GRUB_CMDLINE_LINUX_DEFAULT="quiet splash acpi_backlight=native"
   ```

   If that does not help, try `acpi_backlight=vendor` instead.

2. **Brightness resets to 50% on every boot after a release upgrade** (Intel GPU). Force the Intel GPU to initialise
   correctly and re-attach the eDP panel:

   ```
   GRUB_CMDLINE_LINUX_DEFAULT="quiet splash i915.force_probe=* i915.enable_dpcd_backlight=1 i915.enable_guc=3"
   ```

3. **Only `nvidia_0` is listed** in `ls /sys/class/backlight`, even though
   `lspci -nnk | grep -iA2 "vga\|3d\|display"` shows both GPUs and `prime-select query` reports `on-demand`. Set the
   NVIDIA backlight to full brightness at boot with a systemd service:

   ```bash
   sudo tee /etc/systemd/system/fix-screen-brightness.service > /dev/null <<'EOF'
   [Unit]
   Description=Fix screen brightness
   After=multi-user.target

   [Service]
   Type=oneshot
   ExecStart=/bin/bash -c 'echo 100 > /sys/class/backlight/nvidia_0/brightness'

   [Install]
   WantedBy=multi-user.target
   EOF
   sudo systemctl enable --now fix-screen-brightness.service
   ```
