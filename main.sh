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

# folder where the finished images are placed ( created if it doesn't exist ). Change it to use another folder.
img_output_dir="${BUILD_AREA}/images"

# the details of the build ( debootstrap, kernel compilation, chroot scripts... ) are written here, or shown with -v
build_log=""
verbose=false

# size of the boxes of the menu ( build_menu.sh ) : height and width, in lines and columns
menu_h=20
menu_w=72

source $WORKS/sh/host-tools/display.sh
source $WORKS/sh/distro-fs/rootfs.sh
source $WORKS/sh/distro-fs/distro_keyring.sh
source $WORKS/sh/host-setup/debian_img.sh
source $WORKS/sh/host-setup/projects_items_mgnt.sh
source $WORKS/sh/host-setup/build_conf.sh
source $WORKS/sh/host-setup/py_scripts_init.sh
source $WORKS/sh/host-tools/host_pkgs.sh
source $WORKS/sh/host-tools/kernel_comp.sh
source $WORKS/sh/host-tools/chroot_scripts_init.sh
source $WORKS/sh/menu/build_menu.sh
source $ITEMS/distro/tmp_items

usage() {

    local rpiml="(RPi5|500|500+|cm5|RPi4|400|cm4|cm4s|RPi3|RPi3+|cm3|cm3+|zero2w|RPi2|RPi1|cm1|zero|zerow)"
    
    echo -en "\n[-R] Raspberry pi models : ${rpiml}\n"
    echo -en "                           another model can be added in stock/csv/rpi_models.csv ( There's no warranty ).\n\n"
    echo -en "[-c] item(s) to remove : all -> Deletes the root file system image and the repos.\n"
    echo -en "                         rootfs -> Deletes only the root file system images.\n"
    echo -en "                         repos -> Deletes the directory where the repository are cloned.\n\n"
    echo -en "[-a] cpu architecture : armel -> 32-bit architecture ( 1st Raspberry Pi models )\n"
    echo -en "                        armhf -> 32-bit architecture\n"
    echo -en "                        aarch64 -> 64-bit architecture ( arm64 is also accepted )\n"
    echo -en "                        without -a, the default architecture of the model is used.\n\n"
    echo -en "[-k] this switch allows the kernel configuration.\n\n"
    echo -en "[-u] this switch update the package management system.\n\n"
    echo -en "[-x] this switch compress the image file.\n\n"
    echo -en "[-l] this switch builds a lighter image ( no documentation, no manuals, no recommended packages... ).\n\n"
    echo -en "[-v] this switch shows all the details of the build ( otherwise they are written in build.log ).\n\n"
    echo -en "[-f] the image is described by a .conf file ( see stock/conf/example.conf ).\n"
    echo -en "     when the switch '-f' is being used, the following switches '-R', '-a', '-u' and '-c' aren't usable.\n"  
    echo -en "     the switches '-k', '-l', '-v' and '-x' remain usable.\n\n"
    echo -en "[-h] this switch shows this help.\n\n"
    echo -en "[menu] sudo $(basename "$0") without -R ( or with a .conf file without rpi_model ) opens a menu to choose.\n\n"
    echo -en "usage: $(basename "$0") -R <RPi model> [del][-c (all|rootfs|repos)] [opt][-a (cpu) -k -l -u -v -x]\n"
    echo -en "       $(basename "$0") -f <file.conf> [opt][-k -l -v -x]\n"
    echo -en "       $(basename "$0") [opt][-k -l -v -x]  ( menu )\n"
    echo -en "       $(basename "$0") -h  ( help )\n\n"
    echo -en 'note: You can only build an image as sudo !\n'
    echo
    exit

}

usage_clear_m() {
	
    echo "You are not supposed to use the switch '-c' as sudo."
    exit

}


user_items() {

    # a second Ctrl+C mustn't interrupt the cleaning
    trap '' INT TERM
    local usr_id=$(id -u ${called_by})
    local usr_gid=$(id -g ${called_by})
    
    # the python scripts copied in /tmp are removed
    py_scripts_clr "${WORKS}/py"
    
    # the cache and the log file are given back to the user who launched the project
    raccess_items "${project_itmd}" "${usr_id}" "${usr_gid}"
    [[ -f "${build_log}" ]] && chown ${usr_id}:${usr_gid} "${build_log}"

}

finish() {
	
    # a second Ctrl+C mustn't interrupt the cleaning ( unmounting, giving the cache back... )
    trap '' INT TERM
    sync
    local usr_id=$(id -u ${called_by})
    local usr_gid=$(id -g ${called_by})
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
    user_items
        
    if [[ ${os_build_exec} -ne 0 || ${kernel_install_exec} -ne 0 ]];then 
        
        rm ${img_name}
    
    elif [[ -n "$(losetup -j ${img_name})" ]];then
        
        # the image is still used by a loop device : img_fit would read a file system still in use
        msg_warn "The image is still in use, its size can't be fitted to its content..."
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
declare conf_file
declare menu_req

while getopts ":R:a:c:f:hkluvx" opt; do
    case ${opt} in
        R)
            rpi_model="$OPTARG"
            ;;
            
        a)
            arch="$OPTARG"
            ;;
        
        c)
            clean_req=true
            to_rm="$OPTARG"
            ;;
        
        f)
            conf_file="$OPTARG"
            ;;
        
        h)
            # the help, with or without sudo ( nothing is built )
            usage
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
            
        v)
            verbose=true
            ;;
        
        x)
            img_comp=true
            ;;
       
        \?)
            echo "unrecognized switch: -$OPTARG" 1>&2
            usage
            ;;
            
        :)
            if [[ "$OPTARG" == "c" ]];then
            
                # -c without argument : the same as "all"
                clean_req=true
                to_rm=""
            
            else
            
                echo "The switch -$OPTARG needs an argument." 1>&2
                usage
            
            fi
            ;;
    esac
done
shift $((OPTIND -1))

# a .conf file describes the image ( build_conf.sh ) : the switches that describe it too can't be used with it
if [[ -n "${conf_file}" ]];then

    mixed_sw=""
    [[ -n "${rpi_model}" ]] && mixed_sw="${mixed_sw} -R"
    [[ -n "${arch}" ]] && mixed_sw="${mixed_sw} -a"
    [[ -n "${apt_update}" ]] && mixed_sw="${mixed_sw} -u"
    [[ ${clean_req} = true ]] && mixed_sw="${mixed_sw} -c"
    
    if [[ -n "${mixed_sw}" ]];then
    
        msg_err "${mixed_sw# } can't be used with a .conf file : the image is described in ${conf_file##*/}"
        exit
    
    fi
    
    conf_reading "${conf_file}"
    conf_chck=$?
    
    if [[ ${conf_chck} -eq 2 ]];then
    
        # an incomplete .conf file : the menu asks what is missing, the values of the file are already selected
        msg_warn "${conf_file##*/} doesn't give the model of the Raspberry Pi ( rpi_model=... ) : the menu will ask it"
    
    elif [[ ${conf_chck} -ne 0 ]];then
    
        exit
    
    fi
    
    rpi_model="${conf_model}"
    arch="${conf_arch}"
    apt_update="${conf_update}"
    
    # -l and -x are tolerated with a .conf file : they turn the option on, whatever the .conf file says
    [[ -z "${img_light}" ]] && img_light="${conf_light}"
    [[ -z "${img_comp}" ]] && img_comp="${conf_comp}"
    [[ -n "${rpi_model}" ]] && msg_ok "The image is described by ${conf_file}"

fi

# without model ( no -R, or a .conf file without rpi_model ), the menu asks what is missing ( build_menu.sh )
[[ -z "${rpi_model}" && ${clean_req} != true ]] && menu_req=true

if [[ $(id -u) -ne 0 ]]; then

    if [[ ${clean_req} = true ]];then
        
        # the cache can't be cleaned while a build uses it
        build_lock
        lock_chck=$?
        
        if [[ ${lock_chck} -ne 0 ]];then
        
            msg_err "A build is running, the cache can't be cleaned now..."
            exit
        
        fi
        
        cache_clean "${to_rm}"
    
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
    
elif [[ -z "${rpi_model}" && ${menu_req} != true ]];then
    
    if [[ ${clean_req} = true ]];then

        usage_clear_m
            
    else
        
        usage
    
    fi

else
    
    [[ ${clean_req} = true ]] && usage_clear_m

    apt_pkgs_chck ${apt_update}
    
    if [[ ${menu_req} = true ]];then
    
        # the menu fills rpi_model, arch and the options, then the build goes on as with the switches
        build_menu
        menu_ok=$?
        
        if [[ ${menu_ok} -eq 2 ]];then
        
            exit
        
        elif [[ ${menu_ok} -ne 0 ]];then
        
            clear
            msg_warn "The menu was closed : nothing is built"
            exit
        
        fi
    
    fi
    
    [[ -z ${Kernel_cfg} ]] && Kernel_cfg=false
    [[ -z ${apt_update} ]] && apt_update=false
    [[ -z ${img_light} ]] && img_light=false
    rootfs_flavor=""
    # packages added to the common list ( debian_os_pkgs.lst ) : the full list, or the light list with -l
    pkgs_extra="${ITEMS}/distro/debian_os_pkgs_full.lst"
    pkgs_exclude=""
        
    # only one build at a time : checked before the log file is emptied, it could be the log of the running build
    build_lock
    lock_chck=$?
    
    if [[ ${lock_chck} -ne 0 ]];then
    
        msg_err "A build is already running, wait for its end before starting another one..."
        exit
    
    fi
    
    # a new log file for each build
    build_log="${BUILD_AREA}/build.log"
    /bin/cat /dev/null > "${build_log}"

    # the settings of the user ( usr_settings ) aren't in the repo : they are created from the default ones ( usr_settings.default )
    # it's done at the first build : the next builds use usr_settings as the user edited it
    # usr_settings.default is never edited by the project, usr_settings is ignored by git ( .gitignore )
    if [[ ! -f "${ITEMS}/distro/usr_settings" ]];then

        if [[ ! -f "${ITEMS}/distro/usr_settings.default" ]];then
    
            msg_err "The settings ${ITEMS}/distro/usr_settings.default are missing..."
            exit
    
        fi

        cp "${ITEMS}/distro/usr_settings.default" "${ITEMS}/distro/usr_settings"
    
        # with sudo, the file is given back to the user who launched the project
        [[ "$(id -u)" -eq 0 ]] && chown $(id -u ${called_by}):$(id -g ${called_by}) "${ITEMS}/distro/usr_settings"
        msg_ok "The settings ${ITEMS}/distro/usr_settings have been created from the default ones. You can edit them if needed for your next builds"

    fi
    
    py_mod_chck
    py_funct_init "${WORKS}/py"
    
    # if the build stops before "trap finish EXIT" ( a clone fails, Ctrl+C... ), the cache is still given back to the user
    trap user_items EXIT
    
    # the model and the architecture are checked before anything is downloaded ( rpi_validation.py )
    # it gives the architecture in all its names ( arch, deb_arch, qemu_arch ) and the ID of the line of construction_cfg.csv ( cfg_id )
    rpi_msg=$(rpi_validation.py --models "${csv_fd}/rpi_models.csv" --buildcfg "${csv_fd}/construction_cfg.csv" \
                                --raspberry "${rpi_model}" --architecture "${arch}" --shellvarsf "${rpi_setup}")
    py_chck=$?
    
    if [[ ${py_chck} -ne 0 ]];then
    
        msg_err "${rpi_msg:-The Raspberry Pi model or the architecture is not checked, the build stops here...}"
        exit
    
    elif [[ -n "${rpi_msg}" ]];then
    
        msg_warn "${rpi_msg}"
    
    fi
    
    source "${rpi_setup}"
    
    distro_validation.py --distrov "${csv_fd}/distro_ver.csv" --dsetup "${dist_setup}"
    py_chck=$?
    
    if [[ ${py_chck} -ne 0 ]];then
    
        msg_err "The distribution settings aren't valid, the build stops here..."
        exit
    
    fi
    
    source "${dist_setup}"
    
    repos_harvest.py --repolst "${csv_fd}/repos_lst.csv" --clonedrdir "${repos_dir}" --listdrf "${tmp_lst_cr}"
    py_chck=$?
    
    if [[ ${py_chck} -ne 0 ]];then
    
        msg_err "The repositories can't be checked or cloned, the build stops here..."
        exit
    
    fi
    
    if [[ ${img_light} = true ]];then
        
        echo -en "\n[!] You chose to build a lighter image. Be aware that :\n"
        echo -en "    - the documentation, the manual pages and the translations ( except your language ) are removed.\n"
        echo -en "    - apt won't install the recommended packages anymore, even later on the Raspberry Pi.\n"
        echo -en "    - the packages lists ( in the folder /var/lib/apt/lists ) are going to be removed : you will have to run 'sudo apt update' before installing anything.\n"
        echo -en "    - the packages listed in debian_os_pkgs_full.lst are replaced by the ones in debian_os_pkgs_light.lst.\n"
        echo -en "    - the packages listed in debian_os_pkgs_light_exclude.lst are never installed.\n\n"
        rootfs_flavor="_light"
        pkgs_extra="${ITEMS}/distro/debian_os_pkgs_light.lst"
        
        # packages debootstrap would install anyway ( priority "important" ) : they are excluded ( debootstrap --exclude )
        if [[ -f "${ITEMS}/distro/debian_os_pkgs_light_exclude.lst" ]];then
        
            pkgs_exclude=$(grep '^[^@#]' "${ITEMS}/distro/debian_os_pkgs_light_exclude.lst" | sed -z 's/\n/,/g;s/.$//')
        
        fi
        
        img_n_argv="${DIST}-small-${RELEASE}-${rpi_model}-${arch}.img"

    else

        img_n_argv="${DIST}-${RELEASE}-${rpi_model}-${arch}.img"

    fi

    works_layout.py --buildcfg "${csv_fd}/construction_cfg.csv" --cfgid "${cfg_id}" --chrootsd "${WORKS}/sh/scripts" \
                    --usrchroots "${ITEMS}/distro/usr_settings" --targzrootfs "${project_itmd}/${DIST}-${ID}_${arch}${rootfs_flavor}.tar.gz" \
                    --imgfile "${project_itmd}/${img_n_argv}" --tmpclonedrlf "${tmp_lst_cr}" --shellvarsf "${works_lfh}"
    py_chck=$?
    
    if [[ ${py_chck} -ne 0 ]];then
    
        msg_err "The build settings aren't valid, the build stops here..."
        exit
    
    fi
    
    sed -e 's|[\x2B]|_Plus|g' -i "${works_lfh}"
    source "${works_lfh}"
    
    # the defconfig must exist in the cloned kernel branch : the Raspberry Pi Foundation sometimes removes one ( bcm2711_defconfig for arm in 6.18 )
    # checked now, before the build of the kernel and the debootstrap
    if [[ ! -f "${linux_crep}/arch/${KDEV_ARCH}/configs/${DEFCONFIG}" ]];then
    
        # the kernel repo belongs to the user, not to root : git needs safe.directory to read it
        kernel_branch=$(git -c safe.directory="${linux_crep}" -C "${linux_crep}" rev-parse --abbrev-ref HEAD 2>/dev/null)
        msg_err "The configuration ${DEFCONFIG} doesn't exist for ${KDEV_ARCH} in ${kernel_branch:-this kernel branch} : this kernel branch can't build this image."
        exit
    
    fi
    
    works_chroot_layout.py --usrchroots "${chroot_usr}" --shellvarsf "${works_lfc}" --apturl "${APT_URL}" --urlsec "${APT_URL_SEC}" \
                           --kerneln "${KERNEL}"
    py_chck=$?
    
    if [[ ${py_chck} -ne 0 ]];then
    
        msg_err "The chroot settings aren't valid, the build stops here..."
        exit
    
    fi
    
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
    distro_rootfs "${APT_URL}" "${RELEASE}" "${KEY_FILE}" "${DIST}" "${ID}" "${deb_arch}" "${distro_all_pkg}" "${rootfs_targz}" "${pkgs_exclude}"
    
    boot_size=$(boot_size_calc "${linux_crep}" "${KDEV_ARCH}" "${KERNEL_IMG}" "${firmware_crep}")
    boot_size_chck=$?
    [[ ${boot_size_chck} -ne 0 ]] && exit
    msg_ok "The boot partition will be ${boot_size}B"
    
    # temporary size : the image is reduced to its content at the end ( img_fit )
    os_pre_build "${boot_size}" "${img_work_size}" "${chrootfs}" "${img_name}" "${rootfs_targz}" "${RELEASE}"
    
    os_build "${qemu_arch}" "${chrootfs}" "${firmware_crep}" "${chroot_sdir}" "${works_lfc}"
    os_build_exec=$?
    
    if [[ ${os_build_exec} -eq 0 ]];then
        
        kernel_install "${linux_crep}" "${KDEV_ARCH}" "${KERNEL}" "${KERNEL_IMG}" "${CC_COMPILER}" "${chrootfs}"
        kernel_install_exec=$?
        
    else
        
        msg_err "We can't build the image..."
    
    fi

fi 
