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

expand_script="/usr/local/sbin/expand_rootfs.sh"
expand_service="/etc/systemd/system/expand_rootfs.service"

echo -en "\nThe root file system will be expanded at the first boot...\n"

# the delimiter is quoted : the variables are written as they are, they will be read on the Raspberry Pi
/bin/cat /dev/null > ${expand_script}
/bin/cat <<'expand_rootfs' >> ${expand_script}
#!/bin/bash

# if a step fails, the script stops and the service stays enabled : it will try again at the next boot
set -e

root_mnt=${1:-/}
root_part=$(lsblk -lnpo NAME,MOUNTPOINT | awk -v mnt="${root_mnt}" '$2 == mnt {print $1}')

if [[ -z "${root_part}" ]];then

	echo -en "I can't find the partition mounted on ${root_mnt}...\n"
	exit 1

fi

root_disk="/dev/$(lsblk -no PKNAME "${root_part}")"
part_num=$(cat /sys/class/block/${root_part##*/}/partition 2>/dev/null)

if [[ "${root_disk}" == "/dev/" || -z "${part_num}" ]];then

	echo -en "I can't find the disk of the partition ${root_part}...\n"
	exit 1

fi

echo -en "Expanding the partition ${root_part} to the end of ${root_disk}...\n"

# the partition table is changed, then the kernel is informed of the new size, then the file system is expanded
echo ", +" | sfdisk --no-reread --force -N "${part_num}" "${root_disk}" >/dev/null
partx -u -n "${part_num}" "${root_disk}"
resize2fs "${root_part}"

echo -en "The root file system has been expanded !\n"

# the job is done : the service and this script are removed
systemctl disable expand_rootfs.service
rm -f /etc/systemd/system/expand_rootfs.service /usr/local/sbin/expand_rootfs.sh
systemctl daemon-reload
expand_rootfs

chmod +x ${expand_script}

/bin/cat /dev/null > ${expand_service}
/bin/cat <<expand_unit >> ${expand_service}
[Unit]
Description=Expand the root file system to the whole SD card
After=systemd-remount-fs.service

[Service]
Type=oneshot
ExecStart=${expand_script}

[Install]
WantedBy=multi-user.target
expand_unit

systemctl enable expand_rootfs.service >/dev/null 2>&1
sshkeys_script="/usr/local/sbin/ssh_host_keys.sh"
sshkeys_service="/etc/systemd/system/ssh_host_keys.service"

echo -en "\nThe SSH host keys will be generated at the first boot...\n"

# the delimiter is quoted : the variables are written as they are, they will be read on the Raspberry Pi
/bin/cat /dev/null > ${sshkeys_script}
/bin/cat <<'ssh_host_keys' >> ${sshkeys_script}
#!/bin/bash

process_ends() {

	echo -en "The SSH host keys have been generated !\n"
	# the job is done : the service and this script are removed
	systemctl disable ssh_host_keys.service
	rm -f /etc/systemd/system/ssh_host_keys.service /usr/local/sbin/ssh_host_keys.sh
	systemctl daemon-reload	

}

# if a step fails, the script stops and the service stays enabled : it will try again at the next boot
set -e

# OpenSSH ( full image ) : the missing host keys are created
if [[ -x /usr/sbin/sshd ]];then

	echo -en "Generating the OpenSSH host keys...\n"
	ssh-keygen -A
	process_ends

elif [[ -n "$(command -v dropbearkey)" ]];then

	mkdir -p /etc/dropbear

	for key_type in ed25519 ecdsa rsa
	do

		key_file="/etc/dropbear/dropbear_${key_type}_host_key"

		if [[ ! -f "${key_file}" ]];then

			echo -en "Generating the dropbear ${key_type} host key...\n"
			dropbearkey -t "${key_type}" -f "${key_file}" >/dev/null

		fi

	done
	process_ends

else

	echo -en "The ssh server looks not installed...\n"

fi

ssh_host_keys

chmod +x ${sshkeys_script}

/bin/cat /dev/null > ${sshkeys_service}
/bin/cat <<sshkeys_unit >> ${sshkeys_service}
[Unit]
Description=Generate the SSH host keys of this Raspberry Pi
After=systemd-remount-fs.service
Before=ssh.service ssh.socket dropbear.service

[Service]
Type=oneshot
ExecStart=${sshkeys_script}

[Install]
WantedBy=multi-user.target
sshkeys_unit

systemctl enable ssh_host_keys.service >/dev/null 2>&1

firstlogin_script="/usr/local/sbin/first_login.sh"
firstlogin_hook="/etc/profile.d/first_login.sh"
firstlogin_sudo="/etc/sudoers.d/first_login"
autologin_conf="/etc/systemd/system/getty@tty1.service.d/autologin.conf"
# the uid of the new user ( the default user has the uid 1001, see 1st_stp_os_base_settings.sh )
first_uid=1000

echo -en "\nNew credentials will be asked at the first login...\n"

# the variables are written in the script, the rest is written as it is ( quoted delimiter )
/bin/cat /dev/null > ${firstlogin_script}
echo -en "#!/bin/bash\n\ndefault_user='${user}'\nnew_uid=${first_uid}\nautologin_conf='${autologin_conf}'\n" >> ${firstlogin_script}
/bin/cat <<'first_login' >> ${firstlogin_script}
new_user=""
user_created=false

cancel_login() {

	echo -en "\n\nSkipped : the default credentials are kept, you will be asked again at the next login.\n\n"
	[[ ${user_created} = true ]] && userdel -r "${new_user}" >/dev/null 2>&1
	exit 1

}

trap cancel_login INT

echo -en "\nWelcome !\n\n"
echo -en "For your security, choose a new user name and a new password.\n"
echo -en "If everything goes well, the default user '${default_user}' will be removed.\n"
echo -en "Press Ctrl+C to skip : you will be asked again at the next login.\n\n"

read -r -p "New user name : " new_user

if [[ ! "${new_user}" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]];then

	echo -en "\n'${new_user}' isn't a valid user name ( lowercase letters, digits, - and _ ).\n"
	cancel_login

elif [[ $(id "${new_user}" >/dev/null 2>&1; echo $?) -eq 0 ]];then

	echo -en "\nThe user '${new_user}' already exists.\n"
	cancel_login

else

	read -r -s -p "New password : " new_pass
	echo
	read -r -s -p "Confirm the password : " new_pass_chck
	echo

	if [[ -z "${new_pass}" || "${new_pass}" != "${new_pass_chck}" ]];then

		echo -en "\nThe passwords are empty or don't match.\n"
		cancel_login

	else

		# the new user gets the uid 1000 ( the first user of a Linux system ) if it's free, its group gets the same id
		uid_opt=""
		uid_chck=$(getent passwd "${new_uid}" >/dev/null 2>&1; echo $?)

		if [[ ${uid_chck} -ne 0 ]];then

			uid_opt="-u ${new_uid}"

		else

			echo -en "\nThe uid ${new_uid} is already used : '${new_user}' gets the next free uid.\n"

		fi

	fi

fi

# the new user gets its own group ( -U ) and the same other groups as the default user ( sudo... ), otherwise the administration would be lost
usr_groups=$(id -nG "${default_user}" | tr ' ' '\n' | grep -vx "${default_user}" | paste -sd, -)
useradd ${uid_opt} -U -s /bin/bash -m -G "${usr_groups}" "${new_user}"
useradd_chck=$?

if [[ ${useradd_chck} -ne 0 ]];then

	echo -en "\nThe user '${new_user}' can't be created.\n"
	cancel_login

else

	user_created=true
	chpasswd_chck=$(echo "${new_user}:${new_pass}" | chpasswd >/dev/null 2>&1; echo $?)
	pass_status=$(passwd -S "${new_user}" | awk '{print $2}')

	if [[ ${chpasswd_chck} -ne 0 || "${pass_status}" != "P" ]];then

		echo -en "\nThe password of '${new_user}' can't be set.\n"
		cancel_login

	fi

	# the new credentials are ready : from now on, Ctrl+C is ignored, the end of the job can't be interrupted
	# ( cancel_login would remove the new user while the default user is already locked )
	trap '' INT

	# the settings of the default user ( .bashrc ) are kept
	if [[ -f "/home/${default_user}/.bashrc" ]];then
	
		cp "/home/${default_user}/.bashrc" "/home/${new_user}/.bashrc"
		chown "${new_user}:${new_user}" "/home/${new_user}/.bashrc" 2>/dev/null

	fi

	# the default user is locked now ( password and account ), it's removed at the next boot : it can't be removed while logged in
	usermod -L -e 1 "${default_user}"

fi

/bin/cat /dev/null > /etc/systemd/system/remove_default_user.service
/bin/cat <<remove_unit >> /etc/systemd/system/remove_default_user.service
[Unit]
Description=Remove the default user of the image

[Service]
Type=oneshot
ExecStart=/bin/bash -c 'userdel -r ${default_user}; getent group ${default_user} >/dev/null && groupdel ${default_user}; systemctl disable remove_default_user.service; rm -f /etc/systemd/system/remove_default_user.service; systemctl daemon-reload'

[Install]
WantedBy=multi-user.target
remove_unit

# the screen ( tty1 ) asks the password again from now on
rm -f "${autologin_conf}"
rmdir --ignore-fail-on-non-empty "${autologin_conf%/*}" 2>/dev/null

systemctl daemon-reload
systemctl enable remove_default_user.service >/dev/null 2>&1

# the job is done : the first login files are removed
rm -f /etc/profile.d/first_login.sh /etc/sudoers.d/first_login /usr/local/sbin/first_login.sh

echo -en "\nDone ! After the restart, log in as '${new_user}' ( uid $(id -u "${new_user}") ).\n"
echo -en "The default user '${default_user}' is locked, it will be removed with its group at the next boot.\n"
echo -en "The screen isn't logged in automatically anymore.\n\n"

# nothing more to do in this session : the Raspberry Pi restarts, the default user is removed at the boot
read -r -t 10 -p "The Raspberry Pi restarts in 10 seconds ( press Enter to restart now )... "
echo
systemctl reboot
reboot_chck=$?

if [[ ${reboot_chck} -ne 0 ]];then

	echo -en "\nThe Raspberry Pi can't restart by itself : restart it with 'sudo reboot'.\n\n"

fi
first_login

chmod 755 ${firstlogin_script}

# /etc/profile.d is also read by sh : this file uses the POSIX syntax ( [ ] instead of [[ ]] )
/bin/cat /dev/null > ${firstlogin_hook}
/bin/cat <<first_login_hook >> ${firstlogin_hook}
# first login : new credentials are asked, only to the default user in an interactive terminal
if [ -t 0 ] && [ "\$(id -un)" = "${user}" ] && [ -x ${firstlogin_script} ]; then

	sudo ${firstlogin_script}

fi
first_login_hook

# the default user can run this script as root without typing his password again
/bin/cat /dev/null > ${firstlogin_sudo}
echo -en "${user} ALL=(root) NOPASSWD: ${firstlogin_script}\n" >> ${firstlogin_sudo}
chmod 440 ${firstlogin_sudo}

echo -en "\nThe default user will be logged in automatically on the screen until new credentials are chosen...\n"

# only the screen ( tty1 ) logs in without password : SSH and the serial console still ask the default password
# this file is removed by first_login.sh when the new credentials are created
mkdir -p ${autologin_conf%/*}
/bin/cat /dev/null > ${autologin_conf}
/bin/cat <<autologin_unit >> ${autologin_conf}
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin ${user} --noclear %I \$TERM
autologin_unit
