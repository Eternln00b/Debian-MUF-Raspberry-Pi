#!/bin/bash

img_fit() {

    local img_file=$1
    local rootfs_margin=${2:-32}
    local mnt_old="/mnt/img_fit_old"
    local mnt_new="/mnt/img_fit_new"
    local rootfs_new="${img_file}.rootfs"
    
    sync
    local LOOPDEVS=$(kpartx -avs ${img_file} | awk '{print $3}')
    local LOOPDEVROOTFS=/dev/mapper/$(echo ${LOOPDEVS} | awk '{print $2}')
    local rootfs_label=$(e2label ${LOOPDEVROOTFS} 2>/dev/null)
    
    mkdir -p ${mnt_old} ${mnt_new}
    mount -o ro ${LOOPDEVROOTFS} ${mnt_old}
    local mount_chck=$?
    
    if [[ ${mount_chck} -ne 0 ]];then
    
        msg_warn "I can't mount the root file system, the image keeps its size..."
        kpartx -dvs ${img_file} >/dev/null 2>&1
        rm -rf ${mnt_old} ${mnt_new}
        return 1
    
    fi
    
    # space really taken by the files + the journal ( 16 MiB ) + the margin ( MiB ) + 2% for the inodes tables
    local rootfs_bytes=$(du -sx --block-size=1 ${mnt_old} | cut -f1)
    
    # less than 100 MiB : something is wrong, the image isn't touched
    if [[ -z "${rootfs_bytes}" || ${rootfs_bytes} -lt 104857600 ]];then
    
        msg_warn "The root file system looks empty ( ${rootfs_bytes} bytes ), the image keeps its size..."
        umount -l ${mnt_old} || true
        kpartx -dvs ${img_file} >/dev/null 2>&1
        rm -rf ${mnt_old} ${mnt_new}
        return 1
    
    fi
    local rootfs_mib=$(( ( (rootfs_bytes + (16 + rootfs_margin) * 1048576) * 100 / 98 + 1048575 ) / 1048576 ))
    
    msg_run "The root file system takes $(( rootfs_bytes / 1048576 ))M, its partition will be ${rootfs_mib}M..."
    
    # a new file system with the right size, the files are copied in it
    # the journal ( -J ) and the inodes ( -i, one per 16 KiB ) are fixed, so the size above stays right
    rm -f ${rootfs_new}
    truncate -s ${rootfs_mib}M ${rootfs_new}
    mkfs.ext4 -q -J size=16 -i 16384 -L "${rootfs_label}" ${rootfs_new} >/dev/null 2>&1
    mount -o loop ${rootfs_new} ${mnt_new}
    # cp -a ${mnt_old}/. ${mnt_new}/
    rsync -aHAX --delete --numeric-ids ${mnt_old}/ ${mnt_new}/
    local copy_chck=$?
    local copy_bytes=$(du -sx --block-size=1 ${mnt_new} | cut -f1)
    
    # the copy must hold at least 90% of the data : an empty or partial copy would destroy the image
    if [[ ${copy_chck} -eq 0 && ${copy_bytes} -lt $(( rootfs_bytes * 90 / 100 )) ]];then
    
        msg_warn "The copy holds $(( copy_bytes / 1048576 ))M instead of $(( rootfs_bytes / 1048576 ))M..."
        copy_chck=1
    
    fi
    
    umount -l ${mnt_new} || true
    umount -l ${mnt_old} || true
    kpartx -dvs ${img_file} >/dev/null 2>&1
    rm -rf ${mnt_old} ${mnt_new}
    
    if [[ ${copy_chck} -ne 0 ]];then
    
        msg_warn "The copy of the root file system failed, the image keeps its size..."
        rm -f ${rootfs_new}
        return 1
    
    fi
    
    # the image is cut where the partition 2 starts, the new file system is written there and the partition 2 is resized
    local part_start=$(partx -g -o START -n 2 ${img_file} | tr -d ' ')
    truncate -s $(( part_start * 512 )) ${img_file}
    truncate -s $(( part_start * 512 + rootfs_mib * 1048576 )) ${img_file}
    dd if=${rootfs_new} of=${img_file} bs=4M seek=$(( part_start * 512 )) oflag=seek_bytes conv=notrunc,sparse status=none
    echo ",$(( rootfs_mib * 2048 ))" | sfdisk --no-reread -N 2 ${img_file} >/dev/null 2>&1
    rm -f ${rootfs_new}
    
    msg_ok "The image size is now $(( $(stat -c %s ${img_file}) / 1048576 ))M"
    
}

final_debian_img() {

    local img_name_c="${img_name}.xz"
    local img_file="${img_name##*/}"
    
    mkdir -p "${img_output_dir}"
    chown ${usr_id}:${usr_gid} "${img_output_dir}"
    
    # only the previous build of the same image is replaced, the other files of the folder aren't touched
    rm -f "${img_output_dir}/${img_file}" "${img_output_dir}/${img_file}.xz"

    chown ${usr_id}:${usr_gid} ${img_name}
    chmod 644 ${img_name}
    
    if [[ ${img_comp} = true ]];then
    
        msg_run "Compressing the image ${img_file}..."
        # xz uses at most half of the RAM : it uses less threads instead of saturating the machine
        run_cmd xz -T $(nproc) --memlimit-compress=50% -k -e --best ${img_name}
        local tcomp=$?
        
        if [[ ${tcomp} -ne 0 ]];then
            
            msg_warn "The compression failed with several threads, it's going to take some time with only one..."
            run_cmd xz --memlimit-compress=50% -k --best ${img_name}
		
        fi
        
        rm ${img_name}
        mv ${img_name_c} "${img_output_dir}"
        msg_ok "The image is in ${img_output_dir}/${img_file}.xz"
    
    else
    
        mv ${img_name} "${img_output_dir}"
        msg_ok "The image is in ${img_output_dir}/${img_file}"
            
    fi
    
}
