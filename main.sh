#!/bin/bash

############################################
## Author : https://github.com/Eternln00b ##
############################################

export BUILD_AREA=$(dirname $(readlink -f "$0"))
WORKS="${BUILD_AREA}/dockyard"
ITEMS="${BUILD_AREA}/stock"
called_by="${SUDO_USER:-$(whoami)}"
project_itmd="${BUILD_AREA}/.project-items"
repos_dir="${project_itmd}/git"
csv_fd="${ITEMS}/csv"

# size of the temporary image used during the build. It's a sparse file : only what is written takes space on the disk.
# at the end, img_fit reduces the image to its content. Increase it if you add a lot of packages ( a desktop... )
img_work_size="4G"

source $WORKS/sh/distro-fs/rootfs.sh
source $WORKS/sh/distro-fs/distro_keyring.sh
source $WORKS/sh/host-setup/debian_img.sh
source $WORKS/sh/host-setup/projects_items_mgnt.sh
source $WORKS/sh/host-setup/py_scripts_init.sh
source $WORKS/sh/host-setup/rpi_selection.sh
source $WORKS/sh/host-tools/host_pkgs.sh
source $WORKS/sh/host-tools/kernel_comp.sh
source $WORKS/sh/host-tools/chroot_scripts_init.sh
source $ITEMS/distro/tmp_items

usage() {

    local rpiml="(RPi5|500|500+|cm5|RPi4|400|cm4|cm4s|RPi3|RPi3+|cm3|cm3+|zero2w|RPi2|RPi1|cm1|zero|zerow)"
    
    echo -en "\n[-R] Raspberry pi models : ${rpiml}\n\n"
    echo -en "[-c] item(s) to remove : all -> Deletes the root file system image and the repos.\n"
    echo -en "                         rootfs -> Deletes only the root file system images.\n"
    echo -en "                         repos -> Deletes the directory where the repository are cloned.\n\n"
    echo -en "[-a] cpu architecture : armel -> 32-bit architecture (1st Raspberry Pi models)\n"
    echo -en "                        armhf -> 32-bit architecture\n\n"
    echo -en "                        aarch64 -> 64-bit architecture\n\n"
    echo -en "[-k] this switch allows the kernel configuration.\n\n"
    echo -en "[-u] this switch update the package management system.\n\n"
    echo -en "[-x] this switch compress the image file.\n\n"
    echo -en "[-l] this switch builds a lighter image ( no documentation, no manuals, no recommended packages... ).\n\n"
    echo -en "usage: $(basename "$0") -R <RPi model> [del][-c (all|rootfs|repos)] [opt][-a (cpu) -k -l -u -x]\n\n"
    echo -en 'Note: You can only build an image as sudo !\n'
    echo
    exit

}

usage_clear_m() {
	
    echo "You are not supposed to use the switch '-c' as sudo."
    exit

}


finish() {
	
    sync
    local usr_id=$(id -u ${called_by})
    # reverse order of os_pre_build : the sub-folders first
    local mnt_dirs=("boot" "tmp" "sys" "dev/pts" "dev" "proc")
    
    # a process started in the chroot ( gpg-agent, dirmngr... ) keeps the root file system busy
    for proc_root in /proc/[0-9]*/root
    do
        
        local proc_rootdir=$(readlink "${proc_root}" 2>/dev/null)
        
        if [[ "${proc_rootdir}" == "${chrootfs}" || "${proc_rootdir}" == "${chrootfs}/"* ]];then
            
            local proc_id=${proc_root#/proc/}
            kill -9 ${proc_id%/root} >/dev/null 2>&1 || true
            
        fi
        
    done
    
    sleep 1
    
    for os_dir in "${mnt_dirs[@]}"
    do
        
        if [[ $(mountpoint -q "${chrootfs}/${os_dir}"; echo $?) -eq 0 ]];then
        
            umount "${chrootfs}/${os_dir}" >/dev/null 2>&1 || umount -l "${chrootfs}/${os_dir}" || true
        
        fi
        
    done
    
    if [[ $(mountpoint -q "${chrootfs}"; echo $?) -eq 0 ]];then
    
        umount "${chrootfs}" >/dev/null 2>&1 || umount -l "${chrootfs}" || true
    
    fi
    
    sync
    kpartx -dvs ${img_name} >/dev/null 2>&1
    rm -rf "${chrootfs}"
    py_scripts_clr
    raccess_items ${project_itmd} ${usr_id}
        
    if [[ ${os_build_exec} -ne 0 || ${kernel_install_exec} -ne 0 ]];then 
        
        rm ${img_name}
    
    elif [[ -n "$(losetup -j ${img_name})" ]];then
        
        # the image is still used by a loop device : img_fit would read a file system still in use
        echo -en "[!] The image is still in use, its size can't be fitted to its content...\n"
        final_debian_img
    
    else
        
        img_fit "${img_name}"
        final_debian_img
    
    fi
    
}

declare rpi_model
declare arch
declare Kernel_Ver 
declare Kernel_cfg

while getopts ":R:a:c:klux" opt; do
    case ${opt} in
        R)
            rpi_model="$OPTARG"
            ;;
            
        a)
            arch="$OPTARG"
            ;;
        
        c)
            to_rm="$OPTARG"
            ;;
            
        k)
            Kernel_cfg=true
            ;;
        
        l)
            img_light=true
            ;;
        
        u)
            apt_update=true
            ;;
            
        x)
            img_comp=true
            ;;
       
        \?)
            echo "unrecognized switch: -$OPTARG" 1>&2
            usage
            ;;
            
        :)
            echo "The switch -$OPTARG needs an argument." 1>&2
            usage
            ;;
    esac
done
shift $((OPTIND -1))

if [[ $(id -u) -ne 0 ]]; then

    if [[ -n "${to_rm}" && -d "${project_itmd}" ]];then
     
        case "${to_rm}" in
               
            "all")
                
                rm -rf "${project_itmd}"
                ;;
            
            "rootfs")
            
                for del in $(find "${project_itmd}" -maxdepth 1 -type f -name '*.tar.gz')
                do
                
                    rm "${del}"
                    
                done
                ;;
            
            "repos")

               rm -rf "${repos_dir}"
               ;;
            
            *)
               
               rm -rf "${project_itmd}"
               ;;
        
        esac
    
    else
        
        usage  
                
    fi
         
elif [[ ! -x $(command -v curl) || $(curl -Lfs guthib.com -o /dev/null; echo $?) -ne 0 ]];then
    
    echo '[!] curl is not installed or your are not connected to internet.'
    exit
    
elif [[ ! -x $(command -v lsb_release) || ! $(lsb_release -i | grep -E '(Debian|Ubuntu)') ]];then
    
    echo '[!] This script was written only for Debian or Ubuntu.'
    exit
        
elif [[ ! -x $(command -v dpkg-query) || ! -x $(command -v apt) ]];then
    
    echo '[!] There is an issue with your packages manager.'
    exit
    
elif [[ -z "${rpi_model}" ]];then
    
    if [[ -n "${to_rm}" ]];then

        usage_clear_m
            
    else
        
        usage
    
    fi

else
    
    [[ -n "${to_rm}" ]] && usage_clear_m
    [[ -z ${Kernel_cfg} ]] && Kernel_cfg=false
    [[ -z ${apt_update} ]] && apt_update=false
    [[ -z ${img_light} ]] && img_light=false
    rootfs_flavor=""
    # packages added to the common list ( debian_os_pkgs.lst ) : the full list, or the light list with -l
    pkgs_extra="${ITEMS}/distro/debian_os_pkgs_full.lst"
    pkgs_exclude=""
    
    if [[ ${img_light} = true ]];then
        
        echo -en "\n[!] You chose to build a lighter image. Be aware that :\n"
        echo -en "    - the documentation, the manual pages and the translations ( except your language ) are removed.\n"
        echo -en "    - apt won't install the recommended packages anymore, even later on the Raspberry Pi.\n"
        echo -en "    - the packages lists are removed : you will have to run 'sudo apt update' before installing anything.\n"
        echo -en "    - the packages listed in debian_os_pkgs_full.lst are replaced by the ones in debian_os_pkgs_light.lst.\n"
        echo -en "    - the packages listed in debian_os_pkgs_light_exclude.lst are never installed.\n\n"
        rootfs_flavor="_light"
        pkgs_extra="${ITEMS}/distro/debian_os_pkgs_light.lst"
        
        # packages debootstrap would install anyway ( priority "important" ) : they are excluded ( debootstrap --exclude )
        if [[ -f "${ITEMS}/distro/debian_os_pkgs_light_exclude.lst" ]];then
        
            pkgs_exclude=$(grep '^[^@#]' "${ITEMS}/distro/debian_os_pkgs_light_exclude.lst" | sed -z 's/\n/,/g;s/.$//')
        
        fi
        
    fi
    
    apt_pkgs_chck ${apt_update}
    py_mod_chck

    py_funct_init "${WORKS}/py"
    
    rpi_selected "${rpi_model}" "${arch}"
    
    distro_validation.py --distrov "${csv_fd}/distro_ver.csv" --dsetup "${dist_setup}"
    source "${dist_setup}"
    
    repos_harvest.py --repolst "${csv_fd}/repos_lst.csv" --clonedrdir "${repos_dir}" --listdrf "${tmp_lst_cr}"
    works_layout.py --buildcfg "${csv_fd}/construction_cfg.csv" --raspberry "${rpi_model}" --architecture "${arch}" --chrootsd "${WORKS}/sh/scripts" \
                    --usrchroots "${ITEMS}/distro/usr_settings" --targzrootfs "${project_itmd}/${DIST}-${ID}_${arch}${rootfs_flavor}.tar.gz" \
                    --imgfile "/tmp/${DIST}-${RELEASE}-${rpi_model}-${arch}.img" --tmpclonedrlf "${tmp_lst_cr}" --shellvarsf "${works_lfh}"
    
    sed -e 's|[\x2B]|_Plus|g' -i "${works_lfh}"
    source "${works_lfh}"
    
    works_chroot_layout.py --usrchroots "${chroot_usr}" --shellvarsf "${works_lfc}" --apturl "${APT_URL}" --urlsec "${APT_URL_SEC}" \
                           --kerneln "${KERNEL}"
    
    echo -en "img_light=${img_light}\n" | dd conv=notrunc oflag=append of=${works_lfc} >/dev/null 2>&1

    chroot_scripts_cfg "${chroot_scripts}" "${chroot_sdir}" "${works_lfc}"
    chroot_cfg_check=$?
    [[ ${chroot_cfg_check} -ne 0 ]] && exit
    
    distro_import_key "${DIST}" "${KEY_FILE}" "${ARCHIVE_KEY}"
    keyring_check=$?
    [[ ${keyring_check} -ne 0 ]] && exit
    
    distro_all_pkg=$(deb_pkg_listing "${ID}" "${ITEMS}/distro/debian_os_pkgs.lst" "${pkgs_extra}")
    deb_pkg_chck=$?
    [[ ${deb_pkg_chck} -ne 0 ]] && exit
    
    trap finish EXIT
	
    kernel_comp "${linux_crep}" "${KDEV_ARCH}" "${KERNEL_IMG}" "${CC_COMPILER}" "${DEFCONFIG}" "${Kernel_cfg}"
    distro_rootfs "${APT_URL}" "${RELEASE}" "${KEY_FILE}" "${DIST}" "${ID}" "${KDEV_ARCH}" "${distro_all_pkg}" "${rootfs_targz}" "${pkgs_exclude}"
    
    boot_size=$(boot_size_calc "${linux_crep}" "${KDEV_ARCH}" "${KERNEL_IMG}" "${firmware_crep}")
    boot_size_chck=$?
    [[ ${boot_size_chck} -ne 0 ]] && exit
    echo -en "The boot partition will be ${boot_size}B.\n"
    
    # temporary size : the image is reduced to its content at the end ( img_fit )
    os_pre_build "${boot_size}" "${img_work_size}" "${chrootfs}" "${img_name}" "${rootfs_targz}" "${RELEASE}"
    
    os_build "${arch}" "${chrootfs}" "${firmware_crep}" "${chroot_sdir}" "${works_lfc}"
    os_build_exec=$?
    
    if [[ ${os_build_exec} -eq 0 ]];then
        
        kernel_install "${linux_crep}" "${KDEV_ARCH}" "${KERNEL}" "${KERNEL_IMG}" "${CC_COMPILER}" "${chrootfs}"
        kernel_install_exec=$?
        
    else
        
        echo -en "We can't build the image... \n"
    
    fi

fi 
