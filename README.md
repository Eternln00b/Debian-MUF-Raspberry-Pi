# Debian Made up for Raspberry Pi

<img align="right" width="440" height="440" src="stock/img/logo/rpi_debian.jpg">

The project is a set of scripts that simplifies and automates the process of building a complete and bootable Debian image for the Raspberry Pi SBCs. 

The goal is to build a headless and generic Debian image with the Kernel version of your choice. 
By default, the branch recommended by the Raspberry Pi Foundation is chosen. Also, you can configure the kernel if needed.

It should be also possible to build an Ubuntu image. However, you will have to dig the code.
A proper support for other Debian and Ubuntu based distributions is planned. 

**The default user is "pi" and password is "raspberry"**

<br clear="right">

update 20.12.2026 :

**Three ways to build an image**
- With the switches, as before : `sudo ./main.sh -R RPi4 -l -x`
- With a .conf file : `sudo ./main.sh -f my_build.conf`. The file describes the image, see "stock/conf/example.conf".
  - Only these variables are read : `rpi_model`, `arch`, `img_light`, `img_compress` and `apt_update`. The file is never executed, it can't run any command.
  - With `-f`, the switches `-R`, `-a`, `-u` and `-c` aren't usable. The switches `-k`, `-l`, `-v` and `-x` are usable.
- With a menu : `sudo ./main.sh` alone, or with a .conf file without `rpi_model`. The menu asks the model, the architecture, the options and the settings of the image, shows a summary, then builds. The choices can be saved as a .conf file in the folder "confs", to build the same image again without the menu.
- `./main.sh -h` shows the help.

**The settings of the image**
- "stock/distro/usr_settings.default" contains the default settings ( user, password, hostname, timezone, language, keyboard... ). Don't edit it.
- "stock/distro/usr_settings" is created from it at the first build, and it's ignored by git. Edit it, or change the settings with the menu.

**The models and the architectures**
- The model and the architecture are checked before anything is downloaded. `arm64` is accepted for `aarch64`.
- "stock/csv/rpi_models.csv" lists the possible cases ( `CFG_ID,ARCH,MODEL` ). The `CFG_ID` is the ID of the line of "construction_cfg.csv" used to build the kernel.
- Another board can be added with a new line. The build is possible, but there's no warranty : make sure the configuration of "construction_cfg.csv" is the right one.
- **Raspberry Pi 4, 400, CM4 and CM4S in 32-bit ( armhf )** : the Raspberry Pi Foundation removed `bcm2711_defconfig` for arm from the kernel 6.18. Set `rpi-6.12.y` ( or older ) in "repos_lst.csv". Otherwise, the build stops right after the cloning of the kernel. The 64-bit images aren't concerned.

**Build safety**
- Only one build can run at a time, and the cache can't be cleaned ( `-c` ) during a build.
- The chroot scripts only run in the chroot of the build. If you add your own script in "dockyard/sh/scripts", copy the beginning of an existing script ( `VARS_CHROOT=`, `CHROOT_MARK=` and the condition below them ) : without it, your script isn't protected.
- The user created at the first login gets the uid 1000 ( the default user has the uid 1001 ).

update 12.12.2026 :

Once your credentials are set, the OS reboot itself within 10 seconds : 
<br />
![Screenshot](./stock/img/screenshots/ssh_restarts.jpg)


update 11.12.2026 : 

The default credentials are still **"pi" for the user and "raspberry" for the password**. But from now, you have to change it at first boot.
<br />
<br />By SSH you have to use the default credentials :
![Screenshot](./stock/img/screenshots/ssh_screen.jpg)

It's passwordless by screen.
The keyboard layout is defined in the file "stock/distro/usr_settings". 

update 30.11.2026 : 

**The image**
- The size of the image is now computed automatically. The boot partition fits the kernel and the firmware, and at the end of the build the root file system is reduced to its content. The image is as small as possible.
- The guide https://mattheweaton.net/posts/how-to-enlarge-partitions-in-linux/ isn't necessary anymore. The rootfs is auto expanded at first boot.
- The finished images are placed in the folder "images". You can change it with the variable `img_output_dir` at the top of "main.sh".
- If you add a lot of packages ( a desktop... ), you may have to increase the variable `img_work_size` at the top of "main.sh". It's the size of the temporary image used during the build ( a sparse file, only what is written takes space on the disk ).

**The light image ( -l )**
- No recommended packages, no documentation, no manuals and only the translations of your language.
- dropbear instead of OpenSSH, vi instead of nano.
- The packages index isn't included : run `sudo apt update` once before installing anything.

**The packages**<br />
The packages are now listed in the folder "stock/distro" :
- "debian_os_pkgs.lst" : the packages of both images.
- "debian_os_pkgs_full.lst" : the packages of the full image only.
- "debian_os_pkgs_light.lst" : the packages of the light image only.
- "debian_os_pkgs_light_exclude.lst" : the packages never installed in the light image. Never put an essential package there !

**Security**<br />
Each Raspberry Pi generates its own SSH host keys and its own machine-id at the first boot. The published images don't share them anymore.

**The kernel**
- In "repos_lst.csv", you don't have to edit the kernel branch anymore. You can use a keyword instead of a branch name :
  - `default` : the branch recommended by the Raspberry Pi Foundation ( the default value ).
  - `recent` : the most recent branch whose kernel has been released and already fixed at least once.
  - `latest` : the most recent branch, often a development version.
  - You can still choose any branch or tag of your choice ( `rpi-6.12.y`, `v6.12`... ).
- The keywords only work with the repository of the Raspberry Pi Foundation. The repositories are now checked with git, so they can be hosted anywhere ( GitHub, git.kernel.org... ).
- The kernel is rebuilt automatically when the model or the architecture needs another configuration.
- The mainline kernel ( Linus Torvalds, git.kernel.org ) can be used, but it isn't supported. You will also have to change the defconfig in "construction_cfg.csv" ( `defconfig` for arm64, `multi_v7_defconfig` for armhf ).

**Other changes**
- Only the files needed to boot are cloned from the firmware repository ( about 30 MB instead of 400 MB ).
- More robust build : no service is started in the chroot, the image isn't touched if a step fails, the kernel modules are stripped.

update 29.08.2026 : 
The project has been partially rewritten in Python. Now, if you want to configure your Debian image, you just have to edit the csv files in the folder "stock/csv" :
- The file "repos_lst.csv" contains the repositories url to clone.
- The file "construction_cfg.csv" contains the variables required for the kernel cross-compilation.
- The file "distro_ver.csv" contains the mandatory informations in order to build the image file.<br />
  If you have to change the distribution version, you only have to change the "ID" and the "RELEASE".

update 15.10.2025 : 
~~If you need to expand the rootfs, you can follow this guide https://mattheweaton.net/posts/how-to-enlarge-partitions-in-linux. GParted is also a good solution.~~<br />
Not needed anymore : the root file system is expanded at the first boot ( see the update 30.11.2026 ).

```bash
usage :
[-R] Raspberry pi models : (RPi5|500|500+|cm5|RPi4|400|cm4|cm4s|RPi3|RPi3+|cm3|cm3+|zero2w|RPi2|RPi1|cm1|zero|zerow)
                           another model can be added in stock/csv/rpi_models.csv ( without warranty ).

[-c] item(s) to remove : all -> Deletes the root file system image and the repos.
                         rootfs -> Deletes only the root file system images.
                         repos -> Deletes the directory where the repository are cloned.

[-a] cpu architecture : armel -> 32-bit architecture ( 1st Raspberry Pi models )
                        armhf -> 32-bit architecture
                        aarch64 -> 64-bit architecture ( arm64 is also accepted )
                        without -a, the default architecture of the model is used.

[-k] this switch allows the kernel configuration.

[-u] this switch update the package management system.

[-x] this switch compress the image file.

[-l] this switch builds a lighter image ( no documentation, no manuals, no recommended packages... ).

[-v] this switch shows all the details of the build ( otherwise they are written in build.log ).

[-f] the image is described by a .conf file ( see stock/conf/example.conf ).
     when the switch -f is being used, the following switches -R, -a, -u and -c are not usable.
     the switches -k, -l, -v and -x remain usable.

[-h] this switch shows this help.

[menu] sudo main.sh without -R ( or with a .conf file without rpi_model ) opens a menu to choose.

usage: main.sh -R <RPi model> [del][-c (all|rootfs|repos)] [opt][-a (cpu) -k -l -u -v -x]
       main.sh -f <file.conf> [opt][-k -l -v -x]
       main.sh [opt][-k -l -v -x]  ( menu )
       main.sh -h  ( help )

note: You can only build an image as sudo !
```
examples of installations :
![Screenshot](./stock/img/screenshots/rpi4_ssh.jpg)
![Screenshot](./stock/img/screenshots/rpi2_ssh.jpg)
