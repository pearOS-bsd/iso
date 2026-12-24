# Common part of the boot scripts of /usr/libexec/pearos/boot (sourced): the settings of /etc/pearos.conf and the start of the script's function.
# The script sets name=NAME and defines NAME_start (NAME_stop ...).  "start" does nothing when NAME_enable is set to something else than YES;
# "onestart" does not look at it (the rc.d wrappers of a boot with FreeBSD's init, which have their own switch).
[ -r /etc/pearos.conf ] && . /etc/pearos.conf
checkyesno()
{
	eval _v=\"\$$1\"
	case "$_v" in [Yy][Ee][Ss]|[Tt][Rr][Uu][Ee]|[Oo][Nn]|1) return 0 ;; esac
	return 1
}
boot_run()
{
	_cmd="${1:-start}"
	case "$_cmd" in
	one*)	_cmd="${_cmd#one}" ;;
	start)	eval _v=\"\${${name}_enable:-YES}\"; case "$_v" in [Nn][Oo]) return 0 ;; esac ;;
	esac
	command -v "${name}_${_cmd}" >/dev/null 2>&1 || return 0
	"${name}_${_cmd}"
}
