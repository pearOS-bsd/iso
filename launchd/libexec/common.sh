# Common part of the boot scripts of /usr/libexec/pearos/boot (sourced): the settings of /etc/pearos.conf and the start of the script's function.
# The script sets name=NAME and defines NAME_start (NAME_stop ...).  "start" does nothing when NAME_enable is set to something else than YES;
# "onestart" (a call by hand) does not look at it.
[ -r /etc/pearos.conf ] && . /etc/pearos.conf
checkyesno()
{
	eval _v=\"\$$1\"
	case "$_v" in [Yy][Ee][Ss]|[Tt][Rr][Uu][Ee]|[Oo][Nn]|1) return 0 ;; esac
	return 1
}
# home_library HOME USER: the folders of ~/Library that a Mac's home always has.  Done at every start of a session, not only when the home is new: without
# ~/Library/Containers the open and save panel's view service dies (DesktopServicesPriv, TNode::CopyPathURL on a null node), also in a home kept from an older image.
# Folders that are there keep their contents and modes.
home_library()
{
	for _d in "$1/Library" "$1/Library/Containers" "$1/Library/Group Containers"; do
		[ -d "$_d" ] && continue
		mkdir -p "$_d" && chown "$2" "$_d"
		chmod 700 "$_d"
	done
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
