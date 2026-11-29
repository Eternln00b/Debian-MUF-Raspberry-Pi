#!/bin/bash

raccess_items() {

	local projects_itmd=$1
	local uid=$2
	
	if [[ -n "${projects_itmd}" && -d "${projects_itmd}" ]];then
	
		[[ "$(stat -c "%U:%G" ${project_itmd})" == "root:root" ]] && chown -R ${uid}:${uid} ${projects_itmd}
				
		for r in $(find ${project_itmd} -maxdepth 1 -type f -name '*.tar.gz')
		do
		
			chown ${uid}:${uid} ${r}
		
		done
	
	fi
	
}

cache_clean() {

	local cache_item=$1
	local rootfs_cache=$(find "${project_itmd}" -maxdepth 1 -type f -name '*.tar.gz' 2>/dev/null)
	local repos_cache=""
	
	if [[ -d "${repos_dir}" && -n "$(ls -A "${repos_dir}" 2>/dev/null)" ]];then
	
		repos_cache="${repos_dir}"
	
	fi
	
	if [[ -z "${rootfs_cache}" && -z "${repos_cache}" ]];then
	
		echo -en "The cache is empty, there is nothing to delete.\n"
		return 0
	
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
