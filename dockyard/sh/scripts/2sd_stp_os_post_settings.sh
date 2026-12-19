#!/bin/bash

set -e

VARS_CHROOT=
CHROOT_MARK=

# this script only runs as root, in a chroot ( for every architecture of the host ) and in the rootfs of the build
# CHROOT_MARK is the mark file created by os_build in the rootfs, its path is written by chroot_scripts_cfg ( empty : the script stops )
if [[ "$(id -u)" -ne 0 || "$(stat -c %d:%i /)" == "$(stat -c %d:%i /proc/1/root/. 2>/dev/null)" || ! -f "${CHROOT_MARK}" ]]; then

	echo "you are not in the chroot of the build !"
	exit 1

fi

if [[ ! -f ${VARS_CHROOT} ]];then

	echo -en "[!] The variables aren't set. We have to stop.\n"
	exit 1

fi

source ${VARS_CHROOT}

# LANG ( usr_settings ) is the language of the messages, LANG_CODE is the locale
usr_lang="${LANG}"
lang_short="${LANG_CODE%%_*}"

if [[ -z "${usr_lang}" ]];then

	usr_lang="${lang_short}"

elif [[ "${usr_lang%%[_:.]*}" != "${lang_short}" ]];then

	echo -en "[!] LANG='${usr_lang}' doesn't match LANG_CODE='${LANG_CODE}'.\n"
	echo -en "    The messages will be in '${usr_lang}' and the formats ( dates, currency... ) in '${LANG_CODE}'.\n\n"

fi

export -p LANG="${LANG_CODE}.UTF-8" >/dev/null 2>&1
export -p LANGUAGE="${usr_lang}" >/dev/null 2>&1
export -p LC_ADDRESS="${LANG_CODE}.UTF-8" >/dev/null 2>&1
export -p LC_IDENTIFICATION="${LANG_CODE}.UTF-8" >/dev/null 2>&1
export -p LC_MEASUREMENT="${LANG_CODE}.UTF-8" >/dev/null 2>&1
export -p LC_MONETARY="${LANG_CODE}.UTF-8" >/dev/null 2>&1
export -p LC_NAME="${LANG_CODE}.UTF-8" >/dev/null 2>&1
export -p LC_PAPER="${LANG_CODE}.UTF-8" >/dev/null 2>&1
export -p LC_TELEPHONE="${LANG_CODE}.UTF-8" >/dev/null 2>&1
export -p LC_NUMERIC="${LANG_CODE}.UTF-8" >/dev/null 2>&1
export -p LC_MESSAGES="${LANG_CODE}.UTF-8" >/dev/null 2>&1
export -p LC_TIME="${LANG_CODE}.UTF-8" >/dev/null 2>&1

# /etc/hosts
/bin/cat /dev/null > /etc/hosts
/bin/cat <<hosts >> /etc/hosts
::1 		localhost localhost.localdomain ${hostname}.localdomain
127.0.0.1 	localhost localhost.localdomain ${hostname}.localdomain
127.0.1.1	${hostname}

# The following lines are desirable for IPv6 capable hosts
::1			ip6-localhost ip6-loopback
fe00::0		ip6-localnet
ff00::0		ip6-mcastprefix
ff02::1		ip6-allnodes
ff02::2		ip6-allrouters

hosts

# /etc/default/keyboard
/bin/cat /dev/null > /etc/default/keyboard
/bin/cat <<keyboarconf >> /etc/default/keyboard
# KEYBOARD CONFIGURATION FILE

# Consult the keyboard(5) manual page.

XKBMODEL="${keyb_variant}"
XKBLAYOUT="${keyb_layout}"
XKBVARIANT=""
XKBOPTIONS=""

BACKSPACE="guess"

keyboarconf
dpkg-reconfigure --frontend noninteractive keyboard-configuration

# /etc/journald.conf
/bin/cat /dev/null > /etc/systemd/journald.conf
/bin/cat <<journald_conf >> /etc/systemd/journald.conf
#  This file is part of systemd.
#
#  systemd is free software; you can redistribute it and/or modify it under the
#  terms of the GNU Lesser General Public License as published by the Free
#  Software Foundation; either version 2.1 of the License, or (at your option)
#  any later version.
#
# Entries in this file show the compile time defaults. Local configuration
# should be created by either modifying this file, or by creating "drop-ins" in
# the journald.conf.d/ subdirectory. The latter is generally recommended.
# Defaults can be restored by simply deleting this file and all drop-ins.
#
# Use 'systemd-analyze cat-config systemd/journald.conf' to display the full config.
#
# See journald.conf(5) for details.

[Journal]
Storage=volatile
Compress=yes
#Seal=yes
#SplitMode=uid
#SyncIntervalSec=5m
#RateLimitIntervalSec=30s
#RateLimitBurst=10000
#SystemMaxUse=
#SystemKeepFree=
#SystemMaxFileSize=
#SystemMaxFiles=100
#RuntimeMaxUse=
#RuntimeKeepFree=
#RuntimeMaxFileSize=
#RuntimeMaxFiles=100
#MaxRetentionSec=
#MaxFileSec=1month
#ForwardToSyslog=yes
#ForwardToKMsg=no
#ForwardToConsole=no
#ForwardToWall=yes
#TTYPath=/dev/console
#MaxLevelStore=debug
#MaxLevelSyslog=debug
#MaxLevelKMsg=notice
#MaxLevelConsole=info
#MaxLevelWall=emerg
#LineMax=48K
#ReadKMsg=yes
#Audit=no

journald_conf

# Don't wait forever and a day for the network to come online ( according to https://gist.github.com/stewdk/f4f36c3f6599072583bd40f15b5cdbef )
if [[ -s /lib/systemd/system/networking.service ]]; then

	sed -e 's/TimeoutStartSec=5min/TimeoutStartSec=5sec/' -i /lib/systemd/system/networking.service

fi

if [[ -s /lib/systemd/system/ifup@.service ]]; then

	sed -e '$aTimeoutStopSec=5s' -i /lib/systemd/system/ifup@.service

fi
