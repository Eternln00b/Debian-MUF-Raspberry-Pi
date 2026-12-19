#!/bin/bash

set -e 

easy_append() {

	local txt=$1
	local filetp=$2
	echo "${txt}" | dd conv=notrunc oflag=append of=${filetp} >/dev/null 2>&1

}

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

echo -en "\nWe are in the chroot...\n\n"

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

distro_ID=$(lsb_release -rs)
dist_name=$(lsb_release -cs)

devbootfs=$(blkid --label ${pboot} -o value)
devrootfs=$(blkid --label ${prootfs} -o value)
bootcmd="dwc_otg.lpm_enable=0 console=ttyAMA0,115200 console=tty1 root=PARTUUID=$(blkid -s PARTUUID -o value ${devrootfs}) rootfstype=ext4 fsck.repair=yes cgroup_enable=memory elevator=deadline rootwait"

os_sysfilest=('/boot/cmdline.txt' '/boot/config.txt' '/etc/apt/sources.list' '/etc/default/keyboard' '/etc/hostname' '/etc/hosts' '/etc/fstab' '/etc/systemd/journald.conf')
os_sysfilestxt=('/boot/cmdline.txt' '/etc/hostname' '/etc/timezone')
os_txt_append=("${bootcmd}" "${hostname}" "${timezone}")

apt_light="/etc/apt/apt.conf.d/99_light_img"
dpkg_light="/etc/dpkg/dpkg.cfg.d/99_light_img"

for filep in "${os_sysfilest[@]}"
do

	[[ -f ${filep} ]] && truncate -s 0 ${filep} >/dev/null 2>&1
	
done

while read -r txt_apnd <&3 && read -r files_to_apnd <&4
do

	easy_append "${txt_apnd}" "${files_to_apnd}"

done 3< <(printf "%s\n" "${os_txt_append[@]}") 4< <(printf "%s\n" "${os_sysfilestxt[@]}")

sed -e "s|# ${LANG} UTF-8|${LANG} UTF-8|" -i /etc/locale.gen
locale-gen
update-locale LANGUAGE=${usr_lang} LANG=${LANG} LC_ALL=${LANG}

ln -sf /usr/share/zoneinfo/"${timezone}" /etc/localtime
dpkg-reconfigure --frontend=noninteractive tzdata >/dev/null 2>&1
echo -en "\nThe Timezone has been set...\n"

# the default user gets the uid 1001 : the uid 1000 ( the first user of a Linux system ) is kept for the user created at the first login ( 3rd_stp_os_first_boot.sh )
default_uid=1001

echo -en "\nadding the sudo user : ${user} ( uid ${default_uid} )\n"
useradd -u ${default_uid} -U -s /bin/bash -G sudo,adm,netdev,www-data -m "${user}"
echo "${user}:${password}" | chpasswd
sed -e 's|#force_color_prompt=yes|force_color_prompt=yes|g' -i "${bashrc_usr}"

/bin/cat /dev/null > /boot/config.txt
/bin/cat <<bootconfigtxt >> /boot/config.txt
# For more options and information see
# http://rptl.io/configtxt
# Some settings may impact device functionality. See link above for details

kernel=/boot/${RPi_kernel}.img

# Uncomment some or all of these to enable the optional hardware interfaces
#dtparam=i2c_arm=on
#dtparam=i2s=on
#dtparam=spi=on

# Enable audio (loads snd_bcm2835)
dtparam=audio=on

# Automatically load overlays for detected cameras
camera_auto_detect=1

# Automatically load overlays for detected DSI displays
display_auto_detect=1

# Enable DRM VC4 V3D driver
dtoverlay=vc4-kms-v3d
max_framebuffers=2

# Don't have the firmware create an initial video= setting in cmdline.txt.
# Use the kernel's default instead.
disable_fw_kms_setup=1

# Run in 64-bit mode
# arm_64bit=1

# Disable compensation for displays with overscan
disable_overscan=1

# Run as fast as firmware / board allows
arm_boost=1

bootconfigtxt

if [[ "${M_ARCH}" == "aarch64" ]];then

	sed -e 's|# arm_64bit=1|arm_64bit=1|' -i /boot/config.txt

else

	sed -e '29d;30d;31d' -i /boot/config.txt

fi

# no service is started inside the chroot during the build
/bin/cat /dev/null > /usr/sbin/policy-rc.d
/bin/cat <<policy_rcd >> /usr/sbin/policy-rc.d
#!/bin/sh
exit 101
policy_rcd

chmod +x /usr/sbin/policy-rc.d

/bin/cat /dev/null > ${apt_light}
/bin/cat <<apt_light_conf >> ${apt_light}
APT::Install-Recommends "false";
APT::Install-Suggests "false";
apt_light_conf

/bin/cat /dev/null > ${dpkg_light}
/bin/cat <<dpkg_light_conf >> ${dpkg_light}
path-exclude /usr/share/doc/*
path-include /usr/share/doc/*/copyright
path-exclude /usr/share/man/*
path-exclude /usr/share/info/*
path-exclude /usr/share/locale/*
path-include /usr/share/locale/locale.alias
dpkg_light_conf

/bin/cat /dev/null > /etc/fstab
/bin/cat <<os_mnts >> /etc/fstab
proc            /proc           proc    defaults          0       0
PARTUUID=$(blkid -s PARTUUID -o value ${devbootfs})  /boot/firmware  vfat    defaults          0       2
PARTUUID=$(blkid -s PARTUUID -o value ${devrootfs})  /               ext4    defaults,noatime  0       1

os_mnts

/bin/cat /dev/null > /etc/apt/sources.list
/bin/cat <<etc_apt_sources_list >> /etc/apt/sources.list
# See https://wiki.debian.org/SourcesList for more information.
deb ${APT_URL} ${dist_name} main non-free-firmware
# deb-src ${APT_URL} ${dist_name} main non-free-firmware

deb ${APT_URL} ${dist_name}-updates main non-free-firmware
# deb-src ${APT_URL} ${dist_name}-updates main non-free-firmware

deb ${APT_URL_SEC} ${dist_name}-security main non-free-firmware
# deb-src ${APT_URL_SEC} ${dist_name}-security main non-free-firmware

# Backports allow you to install newer versions of software made available for this release
# deb ${APT_URL} ${dist_name}-backports main non-free-firmware
# deb-src ${APT_URL} ${dist_name}-backports main non-free-firmware

etc_apt_sources_list

echo -en "\nI'm installing the /etc/apt/sources.list...\n" 		

if [[ -n $(apt list -qq --installed 2>&1 | grep -w "sqv") && ${distro_ID} -ge 12 ]];then

	movedf="/etc/apt/sources.list.d/moved-from-main.sources"
	
	echo "I'm modernizing the sources.list..."
	apt modernize-sources -y -qq -o=Dpkg::Use-Pty=0 >/dev/null 2>&1
	m_src_check=$?
	
	if [[ ${m_src_check} -ne 0 ]];then
	
		echo -en "the package manager seems not support the operation modernize-sources...\n\n"
		exit
	
	else
    
        if [[ -f ${movedf} ]];then
        
			sed -e 's|Signed-By:|Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg|' -i ${movedf}
	    
	    else
	    
		    echo -en "I don't have the will to fix this for the moment...\n"
		    exit
		    
	    fi
	
	fi
	
fi

if [[ "${img_light}" == "true" ]];then

	echo -en "\nThe image is going to be lighter...\n"
	langs_kept="${lang_short} ${usr_lang//:/ }"

	for lang_kept in ${langs_kept}
	do

		locale_rule="path-include /usr/share/locale/${lang_kept%%[_.]*}*"
		rule_chck=$(grep -qxF "${locale_rule}" "${dpkg_light}"; echo $?)

		if [[ ${rule_chck} -ne 0 ]];then

			easy_append "path-include /usr/share/locale/${lang_kept%%[_.]*}*" "${dpkg_light}"

		fi

	done

	# the rules above only apply to the next packages, the packages installed by debootstrap are cleaned here
	find /usr/share/doc -mindepth 1 ! -type d ! -name copyright -delete
	find /usr/share/doc -mindepth 1 -type d -empty -delete
	rm -rf /usr/share/man/* /usr/share/info/*

	for locale_dir in $(find /usr/share/locale -mindepth 1 -maxdepth 1 -type d)
	do

		keep_dir=false

		for lang_kept in ${langs_kept}
		do

			if [[ "${locale_dir##*/}" == ${lang_kept%%[_.]*}* ]];then

				keep_dir=true

			fi

		done

		if [[ "${keep_dir}" == "false" ]];then

			rm -rf "${locale_dir}"

		fi

	done

else

	for i in $(find /etc -type f -name "${apt_light##*/}")
	do

		truncate -s 0 "${i}" >/dev/null 2>&1
		rm "${i}"

	done

fi

apt update -y -qq -o=Dpkg::Use-Pty=0 >/dev/null 2>&1
apt clean -y -qq -o=Dpkg::Use-Pty=0 >/dev/null 2>&1
apt autoclean -y -qq -o=Dpkg::Use-Pty=0 >/dev/null 2>&1
apt autoremove -y -qq -o=Dpkg::Use-Pty=0 >/dev/null 2>&1

for i in $(find /var/log -type f)
do

	shred -v -n 1 -z "${i}" >/dev/null 2>&1
	truncate -s 0 "${i}" >/dev/null 2>&1

done

apt upgrade -y -qq -o=Dpkg::Use-Pty=0 >/dev/null 2>&1
