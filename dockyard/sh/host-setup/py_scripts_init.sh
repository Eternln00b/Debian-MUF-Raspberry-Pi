#!/bin/bash

py_funct_init() {
	
	local py_scriptsd=$1
	local dest="/usr/local/sbin"
	
	for s in $(find ${py_scriptsd} -type f -name '*.py')
	do
	
		cp "${s}" "/tmp/${s##*/}"
		chmod +x "/tmp/${s##*/}"
		ln -sf "/tmp/${s##*/}" "${dest}/${s##*/}"
	
	done

}

py_scripts_clr() {

	local py_scriptsd=$1
	local syml_dir="/usr/local/sbin"

	# only the scripts of the project are removed, the other python files of /tmp aren't touched
	for s in $(find ${py_scriptsd} -type f -name '*.py')
	do
	
		[[ -L "${syml_dir}/${s##*/}" ]] && unlink "${syml_dir}/${s##*/}"
		rm -f "/tmp/${s##*/}"
	
	done
	
}
