#!/bin/bash

kernel_comp() {

	local kernel_src_dir=$1
	local K_ARCH=$2
	local K_IMG=$3
	local CC_COMP=$4
	local DEF_CFG=$5
	local K_CFG=$6
	local c_itm="${kernel_src_dir}/arch/${K_ARCH}/boot"
	local PROC=$(nproc)
	local dtbs=$(find ${c_itm}/dts/broadcom -type f -name '*.dtb' 2>/dev/null | wc -l)
	local K_IMG_P=$(find ${c_itm} -type f -name "${K_IMG}" 2>/dev/null)
	# the configuration used for the last build is written here ( architecture:defconfig )
	local kcfg_mark="${kernel_src_dir}/.kernel_build_cfg"
	local kcfg_now="${K_ARCH}:${DEF_CFG}"
	local kcfg_last=""
	
	[[ -f "${kcfg_mark}" ]] && kcfg_last=$(cat "${kcfg_mark}")
	
	# the kernel is built if it's missing, if it was built for another model / architecture, or if the user wants to configure it
	if [[ -z "${K_IMG_P}" || "${dtbs}" -eq 0 || "${kcfg_last}" != "${kcfg_now}" || "${K_CFG}" = true ]];then
		
		cd "${kernel_src_dir}"
		
		if [[ -f "${kernel_src_dir}/.config" && "${kcfg_last}" != "${kcfg_now}" ]];then
		
			# what was built for another configuration is removed, so nothing is mixed
			echo -en "The kernel was built for '${kcfg_last:-an unknown configuration}', it's going to be rebuilt for '${kcfg_now}'...\n"
			make ARCH="${K_ARCH}" CROSS_COMPILE="${CC_COMP}" mrproper &> /dev/null
		
		fi
		
		echo -en "We are going to Build the kernel. It's going to take a while...\n\n"
		rm -f "${kcfg_mark}"
		
		make ARCH="${K_ARCH}" CROSS_COMPILE="${CC_COMP}" "${DEF_CFG}" -j "${PROC}" &> /dev/null
		local exit_code_defcg=$?
		
		if [[ ${exit_code_defcg} -ne 0 ]]; then
		
			echo -en "The kernel configuration ${DEF_CFG} has been not found...\n"
			echo -en "You are maybe better off to change the branch...\n\n"
			exit
		
		else
		
			[[ "${K_CFG}" = true ]] && make ARCH="${K_ARCH}" CROSS_COMPILE="${CC_COMP}" -j "${PROC}" menuconfig
			make ARCH="${K_ARCH}" CROSS_COMPILE="${CC_COMP}" "${K_IMG}" modules dtbs -j "${PROC}"
			local exit_code_build=$?
			echo -en "\n"
			
			if [[ ${exit_code_build} -ne 0 ]]; then
			
				echo -en "The kernel build failed...\n\n"
				exit
			
			fi
			
			echo -en "${kcfg_now}" > "${kcfg_mark}"
		
		fi
		
	fi
		
}

kernel_install() {

	local kernel_src_dir=$1
	local K_ARCH=$2
	local K_BOOT=$3
	local K_IMG=$4
	local CC_COMP=$5
	local ROOT_PART=$6
	local BOOT_PART=${ROOT_PART}/boot
	local brand="broadcom"
	local c_itm="${kernel_src_dir}/arch/${K_ARCH}/boot"
	local PROC=$(nproc)
	local dtbs=$(find "${c_itm}/dts/${brand}" -type f -name '*.dtb' 2>/dev/null | wc -l)
	local K_IMG_P=$(find ${c_itm} -type f -name "${K_IMG}")
	local dtb_bootp="${BOOT_PART}/${brand}"
	
	if [[ -n "${K_IMG_P}" && "${dtbs}" -gt 0 ]];then
	
		cp "${K_IMG_P}" ${BOOT_PART}/${K_BOOT}.img
		cd "${kernel_src_dir}"
		
		make ARCH="${K_ARCH}" CROSS_COMPILE="${CC_COMP}" INSTALL_MOD_PATH="${ROOT_PART}" INSTALL_MOD_STRIP=1 modules_install -j "${PROC}" &> /dev/null
		make ARCH="${K_ARCH}" CROSS_COMPILE="${CC_COMP}" INSTALL_DTBS_PATH="${BOOT_PART}" dtbs_install -j "${PROC}" &> /dev/null
		
		# I'm just bored...
		if [[ "${K_ARCH}" == "arm64" && "$(ls -1 ${dtb_bootp} | wc -l)" -gt 0 ]];then 
		
			for dtb_comp in $(find "${dtb_bootp}" -maxdepth 1 -name "*.dtb")
			do
			
				mv ${dtb_comp} ${BOOT_PART}
			
			done
			
			rm -rf "${dtb_bootp}"
		
		fi
		
		echo -en "\nKernel has been installed !\n\n"
	
	else
	
		echo -en "The kernel looks gone.. ?\n"
		return 1
	
	fi
	
}
