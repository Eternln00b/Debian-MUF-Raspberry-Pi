#!/bin/bash

deb_pkg_listing() {

	local distro_ID=$1
	local deb_basef=$2
	local deb_projectf=$3
	
	if [[ -z ${distro_ID} ]];then
	
		echo -en "I need the Debian ID in order to continue...\n\n"
		return 1
	
	elif [[ -z ${deb_basef} || ! -f ${deb_basef} ]];then
	
		echo -en "I need the base packages list in order to continue...\n\n"
		return 1
		
	else
	
		local pkgs_lst=$(grep '^[^@#]' ${deb_basef} | sed -z 's/\n/,/g;s/.$//')
		
		if [[ -n ${deb_projectf} && -f ${deb_projectf} ]];then
		
			local pkgs_project=$(grep '^[^@#]' ${deb_projectf} | sed -z 's/\n/,/g;s/.$//')
		
		fi
		
		if [[ ${distro_ID} -lt 12 ]];then
		
			fpkgs_list="${pkgs_lst},net-tools,dnsutils,crda,python"
		
		else

			local mdeb_kpkg="bind9-dnsutils,debian-keyring,debian-archive-keyring,iproute2"
			
			if [[ ${distro_ID} -gt 12 ]];then
			
				fpkgs_list="${mdeb_kpkg},python-is-python3,${pkgs_lst}"
			
			else
			
				fpkgs_list="${mdeb_kpkg},${pkgs_lst}"	
			
			fi
			
		fi
		
		if [[ -n ${pkgs_project} ]];then
		
			local afpkgs_lst="${pkgs_project},${fpkgs_list}"
			echo ${afpkgs_lst}
		
		else
		
			echo ${fpkgs_list}
		
		fi
		
	fi
	
}

distro_rootfs() {

	local apt_url=$1
	local rel=$2
	local keyr=$3
	local distro=$4
	local distro_id=$5
	local arch=$6
	local os_inst_pkgs=$7
	local targz_fpath=$8
	local os_excl_pkgs=$9
	local deb_excl=""
	
	# packages never installed ( even with the priority "important" )
	[[ -n "${os_excl_pkgs}" ]] && deb_excl="--exclude=${os_excl_pkgs}"
		
	for r in $(find "${targz_fpath%/*}" -maxdepth 1 -type f -name '*.tar.gz')
	do
	
		if [[  "$(basename "$r")" == "$(basename "${targz_fpath}")" ]]; then 
		
			targz_rootfs=true
			break
				
		fi
	
	done
	
	[[ -z ${targz_rootfs} ]] && targz_rootfs=false
		
	if [[ "${targz_rootfs}" = false ]];then

		local tmp_rootfs="/mnt/rootfs_deb"
		
		echo -en "We have to write and compress the root file system ${targz_fpath##*/}\n"
		echo -en "It's going to take a while...\n\n"

		# a previous build could have left something behind
		for mnt_left in $(awk -v rootfs_dir="${tmp_rootfs}/" 'index($2, rootfs_dir) == 1 {print $2}' /proc/mounts | sort -r)
		do
		
			umount -l "${mnt_left}" || true
		
		done
		
		rm -rf "${tmp_rootfs}"
		mkdir -p "${tmp_rootfs}"
		[[ ${arch} == "aarch64" ]] && arch="arm64"
		debootstrap --keyring="${keyr}" --include=ca-certificates --include="${os_inst_pkgs}" ${deb_excl} --arch="${arch}" "${rel}" "${tmp_rootfs}" "${apt_url}/" >/dev/null 2>&1
		local exit_code_deb=$?
		
		if [[ ${exit_code_deb} -ne 0 ]]; then
		
			echo -en "${distro} ${rel} seems not supported for the ${arch} architecture...\n"
			echo -en "You have to change the release and the distro id variables...\n\n"
			
		
		else
		
			tar --xform s:'^./':: --exclude="lost+found" --exclude="debootstrap" -zcf "${targz_fpath}" -C "${tmp_rootfs}" .
			chown -R ${u_id}:${u_id} "${targz_fpath}"
					
		fi
		
		for mnt_left in $(awk -v rootfs_dir="${tmp_rootfs}/" 'index($2, rootfs_dir) == 1 {print $2}' /proc/mounts | sort -r)
		do
		
			umount -l "${mnt_left}" || true
		
		done
		
		rm -rf "${tmp_rootfs}"
		[[ ${exit_code_deb} -ne 0 ]] && exit
				
	fi
			
}

boot_size_calc() {

	local kernel_src_dir=$1
	local K_ARCH=$2
	local K_IMG=$3
	local firmware_dir=$4
	local boot_margin=${5:-6}
	local c_itm="${kernel_src_dir}/arch/${K_ARCH}/boot"
	local firmware_precomp="${firmware_dir}/boot"
	local K_IMG_P=$(find ${c_itm} -type f -name "${K_IMG}" 2>/dev/null)
	local cluster=4096
	local boot_bytes=0
	local boot_files=()
	
	if [[ -z "${K_IMG_P}" ]];then
	
		echo -en "I can't find the kernel image to compute the size of the boot partition...\n" >&2
		return 1
	
	elif [[ ! -d "${firmware_precomp}" ]];then
	
		echo -en "I can't find the firmware to compute the size of the boot partition...\n" >&2
		return 1
	
	else
	
		boot_files+=("${K_IMG_P}")
		boot_files+=($(find -H "${c_itm}/dts/broadcom" "${c_itm}/dts/overlays" -type f \( -name '*.dtb' -o -name '*.dtbo' -o -name 'README' \) 2>/dev/null))
		boot_files+=($(find "${firmware_precomp}" -maxdepth 1 -type f \( -name 'bootcode.bin' -o -name '*.elf' -o -name '*.dat' -o -name 'COPYING.linux' -o -name 'LICENCE.broadcom' \)))
		
		for boot_file in "${boot_files[@]}"
		do
		
			# on a FAT partition, each file takes at least one cluster
			local file_bytes=$(stat -c %s "${boot_file}")
			boot_bytes=$(( boot_bytes + ( (file_bytes + cluster - 1) / cluster ) * cluster ))
		
		done
		
		# + 10% for the FAT tables and the folders, rounded up to the MiB, + the margin ( MiB )
		local boot_mib=$(( (boot_bytes + boot_bytes / 10 + 1048575) / 1048576 + boot_margin ))
		echo -en "${boot_mib}M"
	
	fi
	
}

os_pre_build() {

	local boot_size=$1
	local img_size=$2
	local mnt_rootfs=$3
	local img_name=$4
	local targz_rootfs=$5
	local dist_name=$6
	local mnt_bootfs=${mnt_rootfs}/boot
	local mnt_dirs=("proc" "dev" "dev/pts" "sys" "tmp")

	[[ ! -d ${mnt_rootfs} ]] && mkdir -p ${mnt_rootfs}
	echo -en "We are going to build the Debian ${dist_name} OS image !\n"

	qemu-img create -f raw ${img_name} ${img_size} > /dev/null 
	(echo "n"; echo "p"; echo "1"; echo "2048"; echo "+${boot_size}"; echo "n"; echo "p"; echo "2"; echo ""; echo ""; 
 	 echo "t"; echo "1"; echo "c"; echo "w") | fdisk ${img_name} > /dev/null
	
	local LOOPDEVS=$(kpartx -avs ${img_name} | awk '{print $3}')
	local LOOPDEVBOOT=/dev/mapper/$(echo ${LOOPDEVS} | awk '{print $1}')
	local LOOPDEVROOTFS=/dev/mapper/$(echo ${LOOPDEVS} | awk '{print $2}')
	
	mkfs.vfat ${LOOPDEVBOOT} >/dev/null 2>&1
	mkfs.ext4 ${LOOPDEVROOTFS} >/dev/null 2>&1

	fatlabel ${LOOPDEVBOOT} Boot >/dev/null 2>&1
	e2label ${LOOPDEVROOTFS} Debian >/dev/null 2>&1

	mount ${LOOPDEVROOTFS} ${mnt_rootfs}
	tar -C ${mnt_rootfs} -xf ${targz_rootfs}
	mount ${LOOPDEVBOOT} ${mnt_bootfs}
		
	for os_dir in "${mnt_dirs[@]}"
	do

		if [[ ${os_dir} == "proc" ]];then
		
			mount -t proc /${os_dir} ${mnt_rootfs}/${os_dir}

		elif [[ ${os_dir} == "sys" ]];then
		
			mount -t sysfs /${os_dir} ${mnt_rootfs}/${os_dir}

		else
		
			mount -o bind /${os_dir} ${mnt_rootfs}/${os_dir}

		fi

	done
	
}

os_build() {

	local rpi_arch=$1
	local mnt_rootfs=$2
	local firmware_dir=$3
	local dev_scripts=$4
	local dev_vars=$5
	local firmware_precomp="${firmware_dir}/boot"
	local mnt_bootfs="${mnt_rootfs}/boot"
	local rootfs_chck=$(mountpoint -q "${mnt_rootfs}"; echo $?)
	local bootfs_chck=$(mountpoint -q "${mnt_bootfs}"; echo $?)

	if [[ ${rootfs_chck} -ne 0 ]];then

		echo -en "The root file system isn't mounted on ${mnt_rootfs}...\n"
		return 1
	
	elif [[ ${bootfs_chck} -ne 0 ]];then
		
		echo -en "The boot partition isn't mounted on ${mnt_bootfs}...\n"
		return 1

	elif [[ ! -d "${firmware_precomp}" ]];then
	
		echo -en "The firmware folder is missing...\n" 
		return 1
	
	else
			
		[[ -f ${firmware_precomp}/COPYING.linux ]] && cp ${firmware_precomp}/COPYING.linux ${mnt_bootfs}
		[[ -f ${firmware_precomp}/LICENCE.broadcom ]] && cp ${firmware_precomp}/LICENCE.broadcom ${mnt_bootfs}
		
		if [[ ! -f ${firmware_precomp}/bootcode.bin ]];then
		
			echo -en "The bootcode ${firmware_precomp}/bootcode.bin is missing...\n"
			return 1
		
		else
		
			cp ${firmware_precomp}/bootcode.bin ${mnt_bootfs}
			for precomp in $(find ${firmware_precomp}/{*.dat,*.elf} -type f)
			do
		
				cp ${precomp} ${mnt_bootfs}
			
			done
		
		fi
		
		echo -en "pboot=Boot\n" | dd conv=notrunc oflag=append of=${dev_vars} >/dev/null 2>&1
		echo -en "prootfs=Debian\n" | dd conv=notrunc oflag=append of=${dev_vars} >/dev/null 2>&1
		[[ ${rpi_arch} == "armhf" || ${rpi_arch} == "armel" ]] && rpi_arch="arm"
		cp $(which qemu-${rpi_arch}-static) ${mnt_rootfs}/usr/bin/
		
		for chrt_script in $(find "${dev_scripts}" -maxdepth 1 -name "*.sh" | sort -V)
		do
	
			chroot "${mnt_rootfs}" "${chrt_script}"
			exit_code=$?
		
			if [[ ${exit_code} -ne 0 ]]; then
		
				echo -en "There's an issue with the chroot script ${chrt_script}...\n"
				return 1
		
			fi
	
		done
		
		rm -rf "${dev_scripts}" "${dev_vars}"
		
		if [[ ${exit_code} -eq 0 ]]; then

			truncate -s 0 ${mnt_rootfs}/usr/bin/qemu-${rpi_arch}-static >/dev/null 2>&1
			unlink ${mnt_rootfs}/usr/bin/qemu-${rpi_arch}-static
		
		fi
		
	fi	
	
}

