#!/bin/bash

raccess_items() {

	local projects_itmd=$1
	local uid=$2
	local gid=$3
	
	if [[ -n "${projects_itmd}" && -d "${projects_itmd}" ]];then
	
		# everything created as root ( clones, kernel build, root file systems ) is given back to the user, at any depth
		# only the wrong owners are changed : -h changes a symbolic link itself, not its target
		find "${projects_itmd}" \( ! -user ${uid} -o ! -group ${gid} \) -exec chown -h ${uid}:${gid} {} + 2>/dev/null
	
	fi
	
}

build_lock() {

	# only one build at a time, for all the copies of the project : the chroot is mounted on fixed paths ( /mnt/... ) and the cache is shared
	# the lock is released by itself when the process ends, even after a crash or a Ctrl+C ( the file descriptor 9 is closed )
	local lock_file="/run/lock/debian-muf-rpi.lock"
	
	if [[ -e "${lock_file}" ]];then
	
		# the file can belong to another user ( a build as root, a cleaning as user ) : reading it is enough to lock it
		exec 9<"${lock_file}"
	
	else
	
		exec 9>>"${lock_file}"
		chmod 644 "${lock_file}" 2>/dev/null
	
	fi
	
	flock -n 9
	local lock_chck=$?
	
	if [[ ${lock_chck} -ne 0 ]];then
	
		return 1
	
	fi

}

cache_clean() {

	local cache_item=$1
	local rootfs_cache=$(find "${project_itmd}" -maxdepth 1 -type f -name '*.tar.gz' 2>/dev/null)
	local repos_cache=""
	
	if [[ -d "${repos_dir}" && -n "$(ls -A "${repos_dir}" 2>/dev/null)" ]];then
	
		repos_cache="${repos_dir}"
	
	fi
	
	# an image left by an interrupted build counts too
	local img_left=$(find "${project_itmd}" -maxdepth 1 -type f -name '*.img*' 2>/dev/null)
	
	if [[ -z "${rootfs_cache}" && -z "${repos_cache}" && -z "${img_left}" ]];then
	
		echo -en "The cache is empty, there is nothing to delete.\n"
		return 0
	
	fi
	
	# an interrupted build can leave files to root : they are given back to the user before anything is deleted
	if [[ -n "$(find "${project_itmd}" ! -user $(id -u) -print -quit 2>/dev/null)" ]];then
	
		msg_warn "Some files of the cache still belong to root ( an interrupted build ? ), your password is needed to give them back to you"
		sudo chown -R "$(id -u):$(id -g)" "${project_itmd}"
		local owner_chck=$?
		
		if [[ ${owner_chck} -ne 0 ]];then
		
			msg_err "The cache can't be given back to you, nothing has been deleted..."
			return 1
		
		fi
		
		msg_ok "The cache belongs to you again"
	
	fi
	
	# -c without argument : the same as "all"
	[[ -z "${cache_item}" ]] && cache_item="all"
	
	if [[ "${cache_item}" != "all" && "${cache_item}" != "rootfs" && "${cache_item}" != "repos" ]];then
	
		echo -en "I don't know '${cache_item}'. What do you want to delete ?\n\n"
		echo -en "  all    -> the root file systems and the repos\n"
		echo -en "  rootfs -> only the root file systems ( $(echo ${rootfs_cache} | wc -w) file(s) )\n"
		echo -en "  repos  -> only the cloned repos\n\n"
		read -r -p "Your choice ( nothing = all ) : " cache_item
		[[ -z "${cache_item}" ]] && cache_item="all"
	
	fi
	
	case "${cache_item}" in
	
		"all")
			rm -rf "${project_itmd}"
			echo -en "The cache has been deleted.\n"
			;;
		
		"rootfs")
			if [[ -z "${rootfs_cache}" ]];then
			
				echo -en "There is no root file system to delete.\n"
			
			else
			
				for del in ${rootfs_cache}
				do
				
					rm "${del}"
				
				done
				
				echo -en "The root file systems have been deleted.\n"
			
			fi
			;;
		
		"repos")
			if [[ -z "${repos_cache}" ]];then
			
				echo -en "There is no repo to delete.\n"
			
			else
			
				rm -rf "${repos_dir}"
				echo -en "The repos have been deleted.\n"
			
			fi
			;;
		
		*)
			echo -en "I don't know '${cache_item}' either, nothing has been deleted.\n"
			return 1
			;;
	
	esac
	
}
