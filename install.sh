#!/bin/bash
printf '%s\n' '[sing-box] 安装脚本已启动，正在检查系统环境…' >&2

author=233boy
# github=https://github.com/233boy/sing-box
# 修改版维护仓库: https://github.com/forevergooe/sing-box-installer

# bash fonts colors
red='\e[31m'
yellow='\e[33m'
gray='\e[90m'
green='\e[92m'
blue='\e[94m'
magenta='\e[95m'
cyan='\e[96m'
none='\e[0m'
_red() { echo -e ${red}$@${none}; }
_blue() { echo -e ${blue}$@${none}; }
_cyan() { echo -e ${cyan}$@${none}; }
_green() { echo -e ${green}$@${none}; }
_yellow() { echo -e ${yellow}$@${none}; }
_magenta() { echo -e ${magenta}$@${none}; }
_red_bg() { echo -e "\e[41m$@${none}"; }

is_err=$(_red_bg 错误!)
is_warn=$(_red_bg 警告!)

err() {
    echo -e "\n$is_err $@\n" && exit 1
}

warn() {
    echo -e "\n$is_warn $@\n"
}

# root
[[ $EUID != 0 ]] && err "当前非 ${yellow}ROOT用户.${none}"

# apt-get, yum, zypper or apk
cmd=$(type -P apt-get || type -P yum || type -P zypper || type -P apk)
[[ ! $cmd ]] && err "此脚本仅支持 ${yellow}(Ubuntu or Debian or CentOS or SUSE or Alpine)${none}."

# systemd or openrc
is_systemd=$(type -P systemctl)
is_openrc=$(type -P rc-service)
[[ ! $is_systemd && ! $is_openrc ]] && {
    err "此系统缺少 ${yellow}(systemctl 或 rc-service)${none}, 请安装 systemd 或确认 OpenRC 已启用."
}

# wget installed or none
is_wget=$(type -P wget)

# x64
case $(uname -m) in
amd64 | x86_64)
    is_arch=amd64
    ;;
*aarch64* | *armv8*)
    is_arch=arm64
    ;;
*)
    err "此脚本仅支持 64 位系统..."
    ;;
esac

is_core=sing-box
is_core_name=sing-box
is_core_dir=/etc/$is_core
is_core_bin=$is_core_dir/bin/$is_core
is_core_repo=SagerNet/$is_core
is_conf_dir=$is_core_dir/conf
is_log_dir=/var/log/$is_core
is_sh_bin=/usr/local/bin/$is_core
is_sh_dir=$is_core_dir/sh
is_sh_repo=forevergooe/sing-box-installer
is_pkg="wget tar bash curl openssl"
# Alpine: gcompat provides glibc compatibility for prebuilt binaries
[[ $cmd =~ apk ]] && is_pkg="$is_pkg gcompat jq"
is_config_json=$is_core_dir/config.json
tmp_var_lists=(
    tmpcore
    tmpsh
    tmpjq
    is_core_ok
    is_sh_ok
    is_jq_ok
    is_pkg_ok
)

# tmp dir
tmpdir=$(mktemp -d) || exit 1
sb_install_tmp=$tmpdir
sb_started=
sb_complete=
sb_service_installed=
sb_bashrc_created=
sb_created_paths=()
sb_created_aliases=()
sb_service_file=
sb_enable_link=
sb_caddy_created=
sb_caddy_service_file=
# 仅记录本次安装新建的路径，回滚时只清理这些内容，不碰安装前已有的文件。
sb_track_path() {
    [[ -e $1 || -L $1 ]] || sb_created_paths+=("$1")
}
sb_prepare_dir() {
    local target=$1 p=$1 d missing=()
    while [[ ! -e $p && ! -L $p ]]; do
        missing=("$p" "${missing[@]}")
        p=$(dirname "$p")
    done
    for d in "${missing[@]}"; do
        sb_created_paths+=("$d")
    done
    mkdir -p "$target"
}
sb_rollback() {
    local rc=$1 i p tmpf
    local -a exclude=()
    if [[ $sb_caddy_created && ( -e $is_caddy_bin || -d $is_caddy_dir || ( $sb_caddy_service_file && -e $sb_caddy_service_file ) ) ]]; then
        if [[ $is_systemd ]]; then
            systemctl stop caddy &>/dev/null
            systemctl disable caddy &>/dev/null
        elif [[ $is_openrc ]]; then
            rc-service caddy stop &>/dev/null
            rc-update del caddy default &>/dev/null
        fi
    fi
    if [[ $sb_service_installed ]]; then
        if [[ $is_systemd ]]; then
            systemctl stop "$is_core" &>/dev/null
            systemctl disable "$is_core" &>/dev/null
        elif [[ $is_openrc ]]; then
            rc-service "$is_core" stop &>/dev/null
            rc-update del "$is_core" default &>/dev/null
        fi
    fi
    if (( ${#sb_created_aliases[@]} )) && [[ -f /root/.bashrc ]]; then
        tmpf=$(mktemp "${TMPDIR:-/tmp}/sb-bashrc.XXXXXX") || tmpf=
        if [[ $tmpf ]]; then
            for p in "${sb_created_aliases[@]}"; do
                exclude+=(-e "$p")
            done
            grep -vxF "${exclude[@]}" /root/.bashrc >"$tmpf" || true
            cat "$tmpf" >/root/.bashrc
            rm -f "$tmpf"
        fi
        [[ $sb_bashrc_created && ! -s /root/.bashrc ]] && rm -f /root/.bashrc
    fi
    # 由深到浅移除本次创建的路径。
    for ((i=${#sb_created_paths[@]}-1; i>=0; i--)); do
        p=${sb_created_paths[i]}
        [[ -n $p ]] && rm -rf -- "$p" 2>/dev/null
    done
    if [[ $sb_service_installed && $is_systemd ]]; then
        systemctl daemon-reload &>/dev/null
    fi
    echo >&2
    if [[ $rc == 0 ]]; then
        echo '已取消安装，已清理本次安装写入的文件；之前已安装的依赖包不会卸载。' >&2
    else
        echo '已清理本次安装写入的文件；之前已安装的依赖包不会卸载。' >&2
    fi
}
sb_finish_install() {
    local rc=$? f leftover= wrote=
    trap - EXIT INT TERM
    rm -rf -- "$sb_install_tmp"
    if (( ${#sb_created_paths[@]} + ${#sb_created_aliases[@]} )) || [[ $sb_service_installed || $sb_bashrc_created ]]; then
        wrote=1
    fi
    if [[ $sb_started && ! $sb_complete ]]; then
        if [[ $wrote ]]; then
            sb_rollback "$rc"
        elif [[ $rc == 0 ]]; then
            echo >&2
            echo '安装已取消，未写入系统文件。' >&2
        else
            echo >&2
            echo '安装未完成，未写入系统文件。' >&2
        fi
    fi
    if [[ $sb_started && ! $sb_complete && $rc != 0 && $wrote ]]; then
        echo '安装未完成。以下路径可能含安装前已有的文件，请核对后再重试：' >&2
        for f in "$is_core_dir" "$is_sh_dir" "$is_core_bin" "$is_config_json" "$is_conf_dir" "$is_sh_bin" "${is_sh_bin/$is_core/sb}" "$is_log_dir" /lib/systemd/system/sing-box.service /etc/init.d/sing-box; do
            if [[ -e $f || -L $f ]]; then printf '  %s\n' "$f" >&2; leftover=1; fi
        done
        if [[ -f /root/.bashrc ]] && grep -Eq '^alias (sb|sing-box)=/usr/local/bin/sing-box$' /root/.bashrc; then
            echo '  /root/.bashrc 中存在 sing-box 别名' >&2; leftover=1
        fi
        [[ $leftover ]] || echo '未发现残留的系统文件。' >&2
    fi
    exit "$rc"
}
# 服务注册与运行状态检查（与配置检查相互独立）。
sb_service_registered() {
    local name=$1
    if [[ $is_systemd ]]; then
        systemctl is-enabled --quiet "$name" 2>/dev/null
    elif [[ $is_openrc ]]; then
        rc-update show default 2>/dev/null | grep -qw "$name"
    else
        return 1
    fi
}
# 取服务管理器记录的“本次服务”主进程 PID：systemd 使用 MainPID，OpenRC 使用 pidfile。
sb_service_pid() {
    local name=$1 pid='' out=''
    if [[ $is_systemd ]]; then
        out=$(systemctl show -p MainPID "$name" 2>/dev/null) || return 1
        pid=${out%%$'\n'*}
        [[ $pid == MainPID=* ]] || return 1
        pid=${pid#MainPID=}
    elif [[ $is_openrc ]]; then
        local pf=${sb_run_dir:-/run}/$name.pid
        [[ -f $pf && ! -L $pf ]] || return 1
        IFS= read -r pid < "$pf" || return 1
    else
        return 1
    fi
    pid=${pid//[[:space:]]/}
    [[ $pid =~ ^[1-9][0-9]*$ ]] || return 1
    printf '%s\n' "$pid"
}
# OpenRC 使用 supervise-daemon 时 pidfile 是超级进程，实际服务是其直接子进程。
# 输出 pidfile 进程的直接子进程 PID；没有子进程文件时按 /proc/<pid>/stat 的 PPID 回退扫描。
sb_openrc_child_pids() {
    local parent=$1 proc_root=${sb_proc_root:-/proc} p stat rest
    local -a list=()
    local cf="$proc_root/$parent/task/$parent/children"
    if [[ -r $cf ]]; then
        read -r -a list < "$cf" || true
        for p in "${list[@]}"; do
            [[ $p =~ ^[1-9][0-9]*$ ]] && echo "$p"
        done
        return 0
    fi
    for p in "$proc_root"/[0-9]*; do
        [[ -r $p/stat ]] || continue
        stat=$(< "$p/stat") || continue
        rest=${stat##*) }
        set -- $rest
        [[ ${1:-} != Z && ${2:-} == "$parent" ]] && echo "${p##*/}"
    done
    return 0
}
# 校验进程命令行参数里包含指定参数（精确匹配，不做子串匹配）。
sb_proc_args_contain() {
    local proc_root=${sb_proc_root:-/proc} pid=$1 x needle found
    shift
    local args
    args=$(tr '\0' '\n' < "$proc_root/$pid/cmdline" 2>/dev/null) || return 1
    for needle in "$@"; do
        found=0
        while IFS= read -r x; do
            if [[ $x == "$needle" ]]; then found=1; break; fi
        done <<< "$args"
        [[ $found == 1 ]] || return 1
    done
    return 0
}
# 校验 PID 对应进程确实是该服务的二进制，且参数指向本次服务使用的配置。
sb_proc_matches_service() {
    local name=$1 bin=$2 pid=$3 proc_root=${sb_proc_root:-/proc}
    local want='' got=''
    [[ $pid =~ ^[1-9][0-9]*$ ]] || return 1
    want=$(readlink -f -- "$bin" 2>/dev/null) || return 1
    [[ -n $want ]] || return 1
    got=$(readlink -f -- "$proc_root/$pid/exe" 2>/dev/null) || return 1
    [[ $got == "$want" ]] || return 1
    case $name in
        "$is_core")
            sb_proc_args_contain "$pid" run -c "$is_config_json" -C "$is_conf_dir" || return 1
            ;;
        caddy)
            sb_proc_args_contain "$pid" run --config "$is_caddyfile" || return 1
            ;;
        *)
            return 1
            ;;
    esac
    return 0
}
# 输出通过身份校验的实际服务进程 PID（写入标准输出）。
sb_service_process_pid() {
    local name=$1 bin=$2 pid='' c=''
    pid=$(sb_service_pid "$name") || return 1
    if [[ $is_openrc ]]; then
        while IFS= read -r c; do
            [[ -n $c ]] || continue
            if sb_proc_matches_service "$name" "$bin" "$c"; then
                printf '%s\n' "$c"
                return 0
            fi
        done < <(sb_openrc_child_pids "$pid")
    fi
    if sb_proc_matches_service "$name" "$bin" "$pid"; then
        printf '%s\n' "$pid"
        return 0
    fi
    return 1
}
# 服务处于运行状态，且服务管理器跟踪的实际服务进程通过身份校验。
sb_service_active_pid() {
    local name=$1 bin=$2
    if [[ $is_systemd ]]; then
        systemctl is-active --quiet "$name" 2>/dev/null || return 1
    elif [[ $is_openrc ]]; then
        rc-service "$name" status >/dev/null 2>&1 || return 1
    else
        return 1
    fi
    sb_service_process_pid "$name" "$bin"
}
sb_service_active() {
    sb_service_active_pid "$1" "$2" >/dev/null
}
sb_service_diag() {
    local name=$1
    if [[ $is_systemd ]]; then
        systemctl status "$name" --no-pager -l 2>&1 | sed -n '1,12p' >&2 || true
        command -v journalctl >/dev/null 2>&1 && journalctl -u "$name" -n 8 --no-pager >&2 2>/dev/null || true
    elif [[ $is_openrc ]]; then
        rc-service "$name" status >&2 2>&1 || true
        [[ -f $is_log_dir/error.log ]] && tail -n 8 "$is_log_dir/error.log" >&2 || true
    fi
}
sb_wait_service() {
    local name=$1 bin=$2 i pid1='' pid2=''
    local attempts=${sb_service_check_attempts:-20}
    local interval=${sb_service_check_interval:-0.5}
    local settle=${sb_service_check_settle:-1}
    for ((i = 1; i <= attempts; i++)); do
        if sb_service_active "$name" "$bin"; then
            pid1=$(sb_service_active_pid "$name" "$bin" 2>/dev/null) || pid1=''
            if [[ -n $pid1 ]]; then
                sleep "$settle" 2>/dev/null || true
                pid2=$(sb_service_active_pid "$name" "$bin" 2>/dev/null) || pid2=''
                if [[ -n $pid2 && $pid1 == "$pid2" ]]; then
                    return 0
                fi
            fi
        fi
        sleep "$interval" 2>/dev/null || true
    done
    return 1
}
# 将预检阶段已校验的 SNI 检测脚本缓存安全迁移到正式目录。
# 返回 0=迁移成功；10=正式目录已有有效缓存而保留；其他=失败。
# 与 sb_cache_cmd/sb_fetch_checker 共用 sb_lock()（即 $cache/.lock）。
sb_cache_verify_file() {
    local dir=$1 id=$2 sum=$3 f h
    [[ $id =~ ^[0-9a-f]{40}$ && $sum =~ ^[0-9a-f]{64}$ ]] || return 1
    f=$dir/$id.sh
    [[ -f $f && ! -L $f ]] || return 1
    h=$(sha256sum -- "$f" 2>/dev/null) || return 1
    [[ ${h%% *} == "$sum" ]] && sb_compatible "$f"
}
sb_migrate_sni_cache() (
    local src=$1 dst=$2 tmp='' cache=$2
    local s_active='' s_hash='' s_prev='' s_prevsum='' d_active='' d_hash='' d_prev='' d_prevsum=''
    local id='' sum='' h=''
    sb_migrate_cleanup() {
        local rc=$?
        trap - EXIT
        [[ -n $tmp ]] && rm -f -- "$tmp"
        exit "$rc"
    }
    trap sb_migrate_cleanup EXIT
    [[ -d $src && ! -L $src && -f $src/current && ! -L $src/current ]] || exit 1
    read -r s_active s_hash s_prev s_prevsum < "$src/current" || exit 1
    sb_cache_verify_file "$src" "$s_active" "$s_hash" || exit 1
    if [[ -n $s_prev || -n $s_prevsum ]]; then
        sb_cache_verify_file "$src" "$s_prev" "$s_prevsum" || { s_prev=''; s_prevsum=''; }
    fi
    [[ ! -L $dst ]] || exit 1
    if [[ -e $dst && ! -d $dst ]]; then exit 1; fi
    [[ ! -L ${dst%/*} ]] || exit 1
    # 与读取/更新/清理共用同一把锁。sb_lock 会创建正式缓存目录及 .lock；
    # 锁目录保持存在（不能删除仍在使用的锁文件，否则等待者可能锁住已删除的 inode）。
    sb_lock || exit 1
    # 正式缓存已有校验有效的当前版本时保留，不覆盖也不降级。
    if [[ -d $dst && -f $dst/current && ! -L $dst/current ]]; then
        read -r d_active d_hash d_prev d_prevsum < "$dst/current" || true
        if sb_cache_verify_file "$dst" "$d_active" "$d_hash"; then
            exit 10
        fi
    fi
    for id in "$s_active" "$s_prev"; do
        [[ -n $id ]] || continue
        if [[ $id == "$s_active" ]]; then sum=$s_hash; else sum=$s_prevsum; fi
        if [[ -f $dst/$id.sh && ! -L $dst/$id.sh ]]; then
            h=$(sha256sum -- "$dst/$id.sh" 2>/dev/null) || h=''
            [[ ${h%% *} == "$sum" ]] && continue
        fi
        sb_cache_verify_file "$src" "$id" "$sum" || exit 1
        tmp=$(mktemp "$dst/.migrate.XXXXXXXX") || exit 1
        cp -- "$src/$id.sh" "$tmp" || exit 1
        chmod 600 -- "$tmp" 2>/dev/null || true
        mv -f -- "$tmp" "$dst/$id.sh" || exit 1
        tmp=''
    done
    tmp=$(mktemp "$dst/.meta.XXXXXXXX") || exit 1
    printf '%s %s %s %s\n' "$s_active" "$s_hash" "$s_prev" "$s_prevsum" >"$tmp" || exit 1
    chmod 600 -- "$tmp" 2>/dev/null || true
    mv -f -- "$tmp" "$dst/current" || exit 1
    tmp=''
    sb_prune_cache "$dst"
    exit 0
)
trap sb_finish_install EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# set up var
for i in ${tmp_var_lists[*]}; do
    export $i=$tmpdir/$i
done

# load bash script.
load() {
    . $is_sh_dir/src/$1
}

# wget add --no-check-certificate
_wget() {
    [[ $proxy ]] && export https_proxy=$proxy
    wget --no-check-certificate "$@"
}

# print a mesage
msg() {
    case $1 in
    warn)
        local color=$yellow
        ;;
    err)
        local color=$red
        ;;
    ok)
        local color=$green
        ;;
    esac

    echo -e "${color}$(date +'%T')${none}) ${2}"
}

# show help msg
show_help() {
    echo '  --non-interactive              只安装基础配置，不创建代理节点'
    echo -e "Usage: $0 [-f xxx | -l | -p xxx | -v xxx | -h]"
    echo -e "  -f, --core-file <path>          自定义 $is_core_name 文件路径, e.g., -f /root/$is_core-linux-amd64.tar.gz"
    echo -e "  -l, --local-install             本地获取安装脚本, 使用当前目录"
    echo -e "  -p, --proxy <addr>              使用代理下载, e.g., -p http://127.0.0.1:2333"
    echo -e "  -v, --core-version <ver>        自定义 $is_core_name 版本, e.g., -v v1.8.13"
    echo -e "  -h, --help                      显示此帮助界面\n"

    exit 0
}

# install dependent pkg
install_pkg() {
    cmd_not_found=
    for i in $*; do
        [[ ! $(type -P $i) ]] && cmd_not_found="$cmd_not_found,$i"
    done
    if [[ $cmd_not_found ]]; then
        pkg=$(echo $cmd_not_found | sed 's/,/ /g')
        msg warn "安装依赖包 >${pkg}"
        if [[ $cmd =~ apk ]]; then
            apk update &>/dev/null
            apk add $pkg &>/dev/null
        else
            $cmd install -y $pkg &>/dev/null
            if [[ $? != 0 ]]; then
                [[ $cmd =~ yum ]] && yum install epel-release -y &>/dev/null
                if [[ $cmd =~ zypper ]]; then
                    $cmd --non-interactive refresh &>/dev/null
                else
                    $cmd update -y &>/dev/null
                fi
                $cmd install -y $pkg &>/dev/null
            fi
        fi
        [[ $? == 0 ]] && >$is_pkg_ok
    else
        >$is_pkg_ok
    fi
}

# download file
download() {
    case $1 in
    core)
        if [[ ! $is_core_ver ]]; then
            msg warn '正在查询 GitHub 上的 sing-box 最新版本…'
            local release
            if ! release=$(_wget -T 15 -t 2 -O - "https://api.github.com/repos/${is_core_repo}/releases/latest"); then
                msg err '访问 GitHub API 失败，请检查网络、DNS 或 API 限流。' >&2
                return 1
            fi
            is_core_ver=$(sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\(v[0-9.]*\)".*/\1/p' <<< "$release" | head -n1)
            [[ $is_core_ver =~ ^v[0-9]+(\.[0-9]+)+$ ]] || {
                msg err 'GitHub API 未返回有效的 sing-box 版本号。' >&2
                return 1
            }
        fi
        [[ $is_core_ver ]] && link="https://github.com/${is_core_repo}/releases/download/${is_core_ver}/${is_core}-${is_core_ver:1}-linux-${is_arch}.tar.gz"
        name=$is_core_name
        tmpfile=$tmpcore
        is_ok=$is_core_ok
        ;;
    sh)
        link=https://github.com/${is_sh_repo}/archive/refs/heads/main.tar.gz
        name="$is_core_name 脚本"
        tmpfile=$tmpsh
        is_ok=$is_sh_ok
        ;;
    jq)
        link=https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-$is_arch
        name="jq"
        tmpfile=$tmpjq
        is_ok=$is_jq_ok
        ;;
    esac

    [[ $link ]] && {
        msg warn "下载 ${name} > ${link}"
        if _wget -T 30 -t 3 -O "$tmpfile" "$link" && [[ -s $tmpfile ]]; then
            mv -f "$tmpfile" "$is_ok" || return 1
            msg ok "${name} 下载完成。"
        else
            msg err "${name} 下载失败或返回空文件：${link}" >&2
            return 1
        fi
    }
}

# get server ip
get_ip() {
    [[ $sb_headless ]] && return 0
    local family trace row
    for family in 4 6; do
        msg warn "正在获取公网 IPv${family} 地址…"
        trace=$(_wget "-$family" -T 10 -t 1 -O - https://one.one.one.one/cdn-cgi/trace) || continue
        while IFS= read -r row; do
            [[ $row =~ ^ip=([0-9a-fA-F:.]+)$ ]] || continue
            ip=${BASH_REMATCH[1]}
            export ip
            return 0
        done <<< "$trace"
    done
    return 1
}

# check background tasks status
check_status() {
    # dependent pkg install fail
    [[ ! -f $is_pkg_ok ]] && {
        msg err "安装依赖包失败"
        if [[ $cmd =~ apk ]]; then
            msg err "请尝试手动安装依赖包: apk update; apk add $is_pkg"
        else
            msg err "请尝试手动安装依赖包: $cmd update -y; $cmd install -y $is_pkg"
        fi
        is_fail=1
    }

    # download file status
    if [[ $is_wget ]]; then
        [[ ! -f $is_core_ok ]] && {
            msg err "下载 ${is_core_name} 失败"
            is_fail=1
        }
        [[ ! -f $is_sh_ok ]] && {
            msg err "下载 ${is_core_name} 脚本失败"
            is_fail=1
        }
        [[ ! -f $is_jq_ok ]] && {
            msg err "下载 jq 失败"
            is_fail=1
        }
    else
        [[ ! $is_fail ]] && {
            is_wget=1
            [[ ! $is_core_file ]] && download core &
            [[ ! $local_install ]] && download sh &
            [[ $jq_not_found ]] && download jq &
            get_ip
            wait
            check_status
        }
    fi

    # found fail status, remove tmp dir and exit.
    [[ $is_fail ]] && {
        exit_and_del_tmpdir
    }
}

# parameters check
pass_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
        --non-interactive) sb_headless=1; shift ;;
        -f | --core-file)
            [[ -z $2 ]] && {
                err "($1) 缺少必需参数, 正确使用示例: [$1 /root/$is_core-linux-amd64.tar.gz]"
            } || [[ ! -f $2 ]] && {
                err "($2) 不是一个常规的文件."
            }
            is_core_file=$2
            shift 2
            ;;
        -l | --local-install)
            [[ ! -f ${PWD}/src/core.sh || ! -f ${PWD}/$is_core.sh ]] && {
                err "当前目录 (${PWD}) 非完整的脚本目录."
            }
            local_install=1
            shift 1
            ;;
        -p | --proxy)
            [[ -z $2 ]] && {
                err "($1) 缺少必需参数, 正确使用示例: [$1 http://127.0.0.1:2333 or -p socks5://127.0.0.1:2333]"
            }
            proxy=$2
            shift 2
            ;;
        -v | --core-version)
            [[ -z $2 ]] && {
                err "($1) 缺少必需参数, 正确使用示例: [$1 v1.8.13]"
            }
            is_core_ver=v${2//v/}
            shift 2
            ;;
        -h | --help)
            show_help
            ;;
        *)
            echo -e "\n${is_err} ($@) 为未知参数...\n"
            show_help
            ;;
        esac
    done
    [[ $is_core_ver && $is_core_file ]] && {
        err "无法同时自定义 ${is_core_name} 版本和 ${is_core_name} 文件."
    }
}

# exit and remove tmpdir
exit_and_del_tmpdir() {
    [[ ! $1 ]] && {
        msg err "哦豁.."
        msg err "安装过程出现错误..."
        echo -e "反馈问题) https://github.com/${is_sh_repo}/issues"
        echo
        exit 1
    }
    exit 0
}

# main
main() {

    # check old version
    [[ -f $is_sh_bin && -d $is_core_dir/bin && -d $is_sh_dir && -d $is_conf_dir ]] && {
        err "检测到脚本已安装, 如需重装，请先备份配置并卸载旧版。"
    }

    sb_headless=
    [[ -t 0 ]] || sb_headless=1
    # check parameters
    [[ $# -gt 0 ]] && pass_args "$@"

    # show welcome msg
    echo
    echo "........... $is_core_name script by $author .........."
    echo

    sb_started=1
    # start installing...
    msg warn "开始安装..."
    [[ $is_core_ver ]] && msg warn "${is_core_name} 版本: ${yellow}$is_core_ver${none}"
    [[ $proxy ]] && msg warn "已启用下载代理"
    # if is_core_file, copy file
    [[ $is_core_file ]] && {
        cp -f $is_core_file $is_core_ok
        msg warn "${yellow}${is_core_name} 文件使用 > $is_core_file${none}"
    }
    # local dir install sh script
    [[ $local_install ]] && {
        >$is_sh_ok
        msg warn "${yellow}本地获取安装脚本 > $PWD ${none}"
    }

    if [[ $is_systemd ]]; then
        msg warn "正在检查系统时间同步…"
        timedatectl set-ntp true &>/dev/null
        [[ $? != 0 ]] && {
            is_ntp_on=1
        }
    fi

    # install dependent pkg
    msg warn "正在检查系统依赖，安装缺失的软件包可能需要几分钟…"
    if [[ $cmd =~ apk ]]; then
        # Alpine: force install full versions to replace BusyBox applets
        apk update &>/dev/null
        apk add $is_pkg &>/dev/null
        [[ $? == 0 ]] && >$is_pkg_ok
    else
        install_pkg $is_pkg &
    fi

    # jq
    if [[ $(type -P jq) ]]; then
        >$is_jq_ok
    else
        jq_not_found=1
    fi
    # if wget installed. download core, sh, jq, get ip
    [[ $is_wget ]] && {
        [[ ! $is_core_file ]] && download core &
        [[ ! $local_install ]] && download sh &
        [[ $jq_not_found ]] && download jq &
        get_ip
    }

    msg warn "等待依赖安装和下载任务完成…"
    wait

    # check background tasks status
    check_status

    # test $is_core_file
    if [[ $is_core_file ]]; then
        mkdir -p $tmpdir/testzip
        tar zxf $is_core_ok --strip-components 1 -C $tmpdir/testzip &>/dev/null
        [[ $? != 0 ]] && {
            msg err "${is_core_name} 文件无法通过测试."
            exit_and_del_tmpdir
        }
        [[ ! -f $tmpdir/testzip/$is_core ]] && {
            msg err "${is_core_name} 文件无法通过测试."
            exit_and_del_tmpdir
        }
    fi

    # get server ip.
    [[ ! $ip && ! $sb_headless ]] && {
        msg err "获取服务器 IP 失败."
        exit_and_del_tmpdir
    }

    # The checker needs jq during preflight. Use a private copy in the temp dir
    # first so that a cancelled preflight never writes to system paths.
    if [[ $jq_not_found ]]; then
        sb_tmp_bin=$tmpdir/preflight-bin
        mkdir -p "$sb_tmp_bin" || exit 1
        cp -f "$is_jq_ok" "$sb_tmp_bin/jq" && chmod +x "$sb_tmp_bin/jq" || exit 1
        export PATH="$sb_tmp_bin:$PATH"
    fi

    msg ok "下载检查通过，正在准备配置预检…"
    # 先在临时目录加载脚本并完成交互预检（协议/端口/SNI），此时尚未写入系统文件。
    sb_stage=$tmpdir/shstage
    mkdir -p "$sb_stage/src" || exit 1
    if [[ $local_install ]]; then
        cp -rf "$PWD/src/." "$sb_stage/src/" || exit 1
        cp -f "$PWD/install.sh" "$PWD/$is_core.sh" "$PWD/LICENSE" "$sb_stage/" || exit 1
    else
        tar zxf "$is_sh_ok" --strip-components 1 -C "$sb_stage" || exit 1
    fi
    sb_sni_cache_dir=$tmpdir/sni-cache
    sb_script_dir=$sb_stage/src
    sb_preflight=1
    . "$sb_stage/src/init.sh" || exit 1
    unset sb_preflight is_use_port is_new_protocol is_no_auto_tls port is_servername
    if [[ ! $sb_headless ]]; then
        ask set_protocol
        sb_setup || exit 1
        sb_prepared=1
    fi
    unset sb_script_dir sb_sni_cache_dir

    # 预检通过后才把临时目录中的 jq 安装到系统路径。
    if [[ $jq_not_found ]]; then
        sb_track_path /usr/bin/jq
        mv -f "$is_jq_ok" /usr/bin/jq && chmod +x /usr/bin/jq || exit 1
        unset jq_not_found
        rm -rf -- "$sb_tmp_bin"
        export PATH=${PATH#"$sb_tmp_bin:"}
    fi

    # qrencode 为可选组件，放在预检之后安装。
    if ! type -P qrencode >/dev/null; then
        if [[ $cmd =~ apk ]]; then
            apk add libqrencode-tools >/dev/null 2>&1
        else
            install_pkg qrencode
        fi
        type -P qrencode >/dev/null || warn '未安装 qrencode，使用 sb qr 前请手动安装。'
    fi

    # create sh dir...
    sb_prepare_dir "$is_sh_dir" || exit 1

    # copy sh file or unzip sh zip file.
    cp -rf "$sb_stage"/. "$is_sh_dir/" || exit 1

    # create core bin dir
    sb_prepare_dir "$is_core_dir/bin" || exit 1
    # copy core file or unzip core zip file
    if [[ $is_core_file ]]; then
        cp -rf $tmpdir/testzip/* $is_core_dir/bin || exit 1
    else
        tar zxf $is_core_ok --strip-components 1 -C $is_core_dir/bin || exit 1
    fi

    # add alias
    if [[ ! -e /root/.bashrc && ! -L /root/.bashrc ]]; then
        sb_bashrc_created=1
    fi
    for alias_name in sb "$is_core"; do
        grep -Fxq "alias $alias_name=$is_sh_bin" /root/.bashrc 2>/dev/null || {
            sb_created_aliases+=("alias $alias_name=$is_sh_bin")
            echo "alias $alias_name=$is_sh_bin" >>/root/.bashrc || exit 1
        }
    done

    # core command
    sb_track_path "$is_sh_bin"
    ln -sf $is_sh_dir/$is_core.sh $is_sh_bin
    sb_track_path "${is_sh_bin/$is_core/sb}"
    ln -sf $is_sh_dir/$is_core.sh ${is_sh_bin/$is_core/sb}

    # chmod
    chmod +x $is_core_bin $is_sh_bin ${is_sh_bin/$is_core/sb} || exit 1

    # create log dir
    sb_prepare_dir "$is_log_dir" || exit 1

    # show a tips msg
    msg ok "生成配置文件..."

    # create service
    load systemd.sh
    is_new_install=1
    if [[ $is_systemd ]]; then
        sb_service_file=/lib/systemd/system/$is_core.service
        sb_enable_link=/etc/systemd/system/multi-user.target.wants/$is_core.service
    elif [[ $is_openrc ]]; then
        sb_service_file=/etc/init.d/$is_core
    fi
    [[ $sb_service_file ]] && sb_track_path "$sb_service_file"
    [[ $sb_enable_link ]] && sb_track_path "$sb_enable_link"
    sb_service_installed=1
    install_service $is_core &>/dev/null

    # create condf dir
    sb_prepare_dir "$is_conf_dir" || exit 1

    # 以下内容可能在生成配置或安装 Caddy 时由本次安装新建，失败或中断时一并回滚。
    sb_track_path "$is_config_json"
    if [[ ! -e $is_caddy_bin && ! -d $is_caddy_dir ]]; then
        sb_caddy_created=1
        sb_track_path "$is_caddy_bin"
        sb_track_path "$is_caddy_dir"
        if [[ $is_systemd ]]; then
            sb_caddy_service_file=/lib/systemd/system/caddy.service
            sb_track_path "$sb_caddy_service_file"
            sb_track_path /etc/systemd/system/multi-user.target.wants/caddy.service
        elif [[ $is_openrc ]]; then
            sb_caddy_service_file=/etc/init.d/caddy
            sb_track_path "$sb_caddy_service_file"
        fi
    fi

    is_core_ver=$("$is_core_bin" version | head -n1 | cut -d ' ' -f3)
    # 首次安装：生成配置期间只写文件，不重启服务、不提前输出节点信息。
    sb_install_defer=1
    if [[ $sb_headless ]]; then
        create config.json
        [[ -s $is_config_json ]] || exit 1
    else
        is_main_start=1
        add
        [[ -s $is_config_json && -s $is_json_file ]] || exit 1
    fi
    # 先检查配置合法性；失败时尚未启动服务，由 EXIT 处理回滚本次写入。
    if ! "$is_core_bin" check -c "$is_config_json" -C "$is_conf_dir"; then
        msg err "配置检查失败：生成的配置不合法，未启动服务。"
        exit 1
    fi
    msg ok "配置检查通过：配置合法。"

    # 配置合法后再启动服务；服务管理命令本身返回非零即视为失败，不能沿用旧的运行进程。
    if ! manage restart; then
        sb_service_diag "$is_core"
        msg err "服务启动命令执行失败：无法重启 $is_core 服务。"
        exit 1
    fi
    if [[ $sb_install_pending_caddy ]] && ! manage restart caddy; then
        sb_service_diag caddy
        msg err "服务启动命令执行失败：无法重启 Caddy 服务。"
        exit 1
    fi

    # 独立确认服务已注册且运行正常（启动失败、端口被占用或启动后退出都会在此失败）。
    if ! sb_service_registered "$is_core"; then
        msg err "服务状态检查失败：$is_core 服务未注册或未设置开机启动。"
        exit 1
    fi
    if ! sb_wait_service "$is_core" "$is_core_bin"; then
        sb_service_diag "$is_core"
        msg err "服务状态检查失败：$is_core 未正常运行。"
        exit 1
    fi
    msg ok "服务状态检查通过：$is_core 运行正常。"
    if [[ $sb_install_pending_caddy ]]; then
        if ! sb_service_registered caddy; then
            msg err "服务状态检查失败：Caddy 服务未注册或未设置开机启动。"
            exit 1
        fi
        if ! sb_wait_service caddy "$is_caddy_bin"; then
            sb_service_diag caddy
            msg err "服务状态检查失败：Caddy 未正常运行。"
            exit 1
        fi
        msg ok "服务状态检查通过：Caddy 运行正常。"
    fi

    # 安装已成功：将预检阶段通过校验的 SNI 检测脚本缓存迁移到正式目录。
    if [[ -f $sb_install_tmp/sni-cache/current && ! -L $sb_install_tmp/sni-cache/current ]]; then
        sb_migrate_sni_cache "$sb_install_tmp/sni-cache" "$is_core_dir/cache/reality-sni"
        case $? in
            0) msg ok "SNI 缓存迁移成功。" ;;
            10) msg ok "已有有效 SNI 缓存，继续保留。" ;;
            *) warn "SNI 缓存迁移失败，不影响本次安装。" ;;
        esac
    fi

    unset sb_install_defer
    sb_complete=1
    msg ok "安装成功。"
    if [[ $sb_headless ]]; then
        echo '非交互安装：未创建代理节点。请在终端运行 sb add 添加配置。'
    else
        info
    fi
    # remove tmp dir and exit.
    exit_and_del_tmpdir ok
}

# start.
main "$@"
