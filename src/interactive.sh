# Interactive fork of 233boy/sing-box, 2026-12-27. GPL-3.0.
sb_quit() {
    echo '已退出脚本。' >&2
    exit 0
}
sb_random_port() {
    local p tries
    for ((tries=0; tries<128; tries++)); do
        p=$((1024 + ((RANDOM * 32768 + RANDOM) % 64512)))
        [[ $p == "$1" || $p == "$2" ]] && continue
        sb_busy "$p" && continue
        REPLY=$p
        echo "随机端口：$p" >&2
        return 0
    done
    echo '未找到可用端口，请重试。' >&2
    return 1
}
sb_port() {
    local p
    while :; do
        printf '%s（1–65535，回车/R 随机，Q 退出）：' "$1" >&2
        IFS= read -r p || return 1
        case ${p,,} in
            q) sb_quit ;;
            ''|r) sb_random_port "$2" "$4"; return $? ;;
        esac
        if [[ ! $p =~ ^[1-9][0-9]{0,4}$ ]] || (( p > 65535 )); then
            echo '端口格式错误。' >&2
        elif [[ $p == "$2" || $p == "$4" ]]; then
            echo '不能与另一个监听端口相同。' >&2
        elif [[ $p != "$3" ]] && sb_busy "$p"; then
            echo '端口已被占用。' >&2
        else
            REPLY=$p; return 0
        fi
    done
}
# Remote/target port: explicit number only, no occupancy check, Q exits.
sb_target_port() {
    local p
    while :; do
        printf '%s（1–65535，Q 退出脚本）：' "$1" >&2
        IFS= read -r p || return 1
        [[ ${p,,} != q ]] || sb_quit
        if [[ ! $p =~ ^[1-9][0-9]{0,4}$ ]] || (( p > 65535 )); then
            echo '端口格式错误。' >&2
        else
            REPLY=$p; return 0
        fi
    done
}
sb_busy() {
    local f row addr hex state has_proc=
    printf -v hex '%04X' "$1"
    for f in /proc/net/tcp /proc/net/tcp6 /proc/net/udp /proc/net/udp6; do
        [[ -r $f ]] || continue
        has_proc=1
        while read -r row addr row state row; do
            [[ ${addr##*:} == "$hex" && ( $state == 0A || $f == */udp* ) ]] && return 0
        done < "$f"
    done
    if [[ ! $has_proc ]]; then
        [[ $(is_test port_used "$1") ]]
        return $?
    fi
    return 1
}
# Run in a private working directory. Keep the last valid release for offline use.
sb_prune_cache() {
    local dir=$1 active hash previous prevsum f name
    read -r active hash previous prevsum < "$dir/current" || return 0
    [[ $active =~ ^[0-9a-f]{40}$ ]] || return 0
    for f in "$dir"/*.sh; do
        name=${f##*/}; name=${name%.sh}
        [[ $name =~ ^[0-9a-f]{40}$ && $name != "$active" && $name != "$previous" ]] || continue
        [[ -f $f && ! -L $f ]] && rm -f -- "$f"
    done
    return 0
}
sb_keys() {
    local line key out=''
    local -a words
    while IFS= read -r line; do
        [[ $line =~ ^[[:space:]]*CAT_KEYS=\(([^\)]*)\) ]] || continue
        line=${BASH_REMATCH[1]}; line=${line//\"/}; line=${line//\'/}
        read -r -a words <<< "$line"
        for key in "${words[@]}"; do
            [[ $key =~ ^[a-z][a-z0-9_-]*$ ]] || return 1
            out+="${out:+ }$key"
        done
        [[ $out ]] || return 1
        echo "$out"; return 0
    done < "$1"
    return 1
}
sb_compatible() {
    bash -n "$1" && grep -Fq '本机最优 SNI 排名' "$1" &&
    grep -Eq 'SEL_CATS|run_selected' "$1" && grep -Fq '[全合规]' "$1" && sb_keys "$1" >/dev/null
}
sb_verified() {
    local f="$cache/$1.sh" h
    [[ $1 =~ ^[0-9a-f]{40}$ && $2 =~ ^[0-9a-f]{64}$ && -f $f && ! -L $f ]] || return 1
    h=$(sha256sum "$f") && [[ ${h%% *} == "$2" ]] && sb_compatible "$f"
}
sb_lock() {
    [[ ! -L $cache ]] || return 1
    if [[ ! -d $cache ]]; then
        mkdir -p -m 700 "$cache" 2>/dev/null || mkdir -p "$cache" || return 1
        chmod 700 "$cache" 2>/dev/null || true
    fi
    if command -v flock >/dev/null; then exec 9>"$cache/.lock" && flock 9 || return 1; fi
    if [[ -f $cache/current && ! -L $cache/current ]]; then
        read -r old sum previous prevsum < "$cache/current" || old=''
    fi
    return 0
}
sb_cache_cmd() (
    local cache="${sb_sni_cache_dir:-$is_core_dir/cache/reality-sni}" old='' sum='' previous='' prevsum='' f answer
    [[ -d $cache ]] || { echo '暂无 SNI 缓存。'; return 0; }
    sb_lock || exit 1
    case $1 in
        status)
            if sb_verified "$old" "$sum"; then echo "当前版本 ${old:0:8}：本地校验正常"; else echo '当前缓存缺失或无效'; fi
            if sb_verified "$previous" "$prevsum"; then echo "回退版本 ${previous:0:8}：本地校验正常"; else echo '暂无可验证的回退版本'; fi
            ;;
        clear)
            printf '仅删除检测脚本缓存及版本记录，不影响节点。输入 CLEAR 确认：' >&2
            IFS= read -r answer && [[ $answer == CLEAR ]] || { echo '已取消'; return 0; }
            for f in "$cache"/*.sh; do
                [[ ${f##*/} =~ ^[0-9a-f]{40}\.sh$ && -f $f && ! -L $f ]] || continue
                rm -f -- "$f" || exit 1
            done
            rm -f -- "$cache/current" && echo 'SNI 缓存已清理。' ;;
    esac
)
sb_fetch_checker() (
    local cache="${sb_sni_cache_dir:-$is_core_dir/cache/reality-sni}" file=Reality-SNI-Check.sh
    local old='' sum='' previous='' prevsum='' latest='' digest tmp ref tag=提交
    local repo=chnnic/Reality-SNI-Check
    local -a fetch=(curl -fsSLk --connect-timeout 8 --max-time 25 --retry 1)
    sb_lock || exit 1
    if sb_verified "$old" "$sum"; then
        echo "本地缓存 ${old:0:8} 校验正常。" >&2
    elif sb_verified "$previous" "$prevsum"; then
        old=$previous; sum=$prevsum
        tmp=$(mktemp "$cache/.meta.XXXXXXXX") || exit 1
        printf '%s %s\n' "$old" "$sum" > "$tmp" && mv -f "$tmp" "$cache/current" || exit 1
        echo "当前缓存无效，已恢复上一有效版本 ${old:0:8}。" >&2
    else
        old=''; sum=''; echo '暂无有效缓存。' >&2
    fi
    echo '正在检查 Reality-SNI-Check.sh 更新…' >&2
    latest=$("${fetch[@]}" "https://api.github.com/repos/$repo/commits?sha=main&path=$file&per_page=1" | jq -er '.[0].sha') || latest=''
    if [[ $latest =~ ^[0-9a-f]{40}$ ]]; then
        if [[ $latest == "$old" ]]; then
            sb_prune_cache "$cache"
            echo "已是最新版 ${old:0:8}，复用缓存。" >&2
            cp "$cache/$old.sh" "$file"; exit $?
        fi
        ref=$latest
    elif [[ $old ]]; then
        echo "API 暂不可用，使用已验证缓存 ${old:0:8}。" >&2
        cp "$cache/$old.sh" "$file"; exit $?
    else
        ref=main; tag=内容摘要
        echo 'API 暂不可用且无有效缓存，尝试从 main 下载。' >&2
    fi
    if "${fetch[@]}" "https://raw.githubusercontent.com/$repo/$ref/$file" -o candidate &&
       sb_compatible candidate && digest=$(sha256sum candidate); then
        digest=${digest%% *}
        [[ $ref == main ]] && latest=${digest:0:40}
        tmp=$(mktemp "$cache/.new.XXXXXXXX") || exit 1
        if cp candidate "$tmp" && mv -f "$tmp" "$cache/$latest.sh" &&
           tmp=$(mktemp "$cache/.meta.XXXXXXXX") && printf '%s %s %s %s\n' "$latest" "$digest" "$old" "$sum" > "$tmp" &&
           mv -f "$tmp" "$cache/current"; then
            mv candidate "$file" || exit 1
            sb_prune_cache "$cache"
            echo "已更新检测脚本（$tag ${latest:0:8}）。" >&2
            exit 0
        fi
        rm -f -- "$tmp"
    fi
    [[ $old ]] || exit 1
    echo "更新失败，继续使用已验证缓存 ${old:0:8}。" >&2
    cp "$cache/$old.sh" "$file"
)
sb_check() (
    set -o pipefail
    local d tool
    for tool in curl openssl timeout sha256sum jq; do
        command -v "$tool" >/dev/null || { echo "缺少 $tool，请安装后重试。" >&2; exit 1; }
    done
    umask 077
    d=$(mktemp -d) || exit 1
    trap 'rm -rf -- "$d"' EXIT
    cd "$d" || exit 1
    sb_fetch_checker || exit 1
    local keys
    keys=$(sb_keys Reality-SNI-Check.sh) || exit 1
    printf 'SB_KEYS:%s\n' "$keys"
    unset SNI_HOSTS
    if [[ $1 ]]; then
        bash ./Reality-SNI-Check.sh -c "$1" </dev/null | tee result.log >&2 || exit 1
    else
        bash ./Reality-SNI-Check.sh -c "$keys" </dev/null | tee result.log >&2 || exit 1
    fi
    grep -Fq '本机最优 SNI 排名' result.log || exit 1
    cat result.log
)
sb_valid_host() {
    local h=$1
[[ ${#h} -le 253 && $h =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[A-Za-z]{2,63}$ ]]
}
sb_pick_big_sni() {
    local -a servername_list=(
        www.amazon.com
        www.ebay.com
        www.paypal.com
        www.cloudflare.com
        dash.cloudflare.com
        aws.amazon.com
    )
    local n i=0 h
    printf '\n【大厂指定SNI · 内置域名】\n\n' >&2
    for h in "${servername_list[@]}"; do
        printf '  %d) %s\n' "$((++i))" "$h" >&2
    done
    printf '%s\n' '  0) 返回上一级' '  Q) 退出脚本' >&2
    while :; do
        printf '请选择域名（1–6，无默认项）：' >&2
        IFS= read -r n || return 1
        case ${n,,} in
            q) sb_quit ;;
            0) return 3 ;;
            [1-6]) is_servername=${servername_list[n-1]}; echo "已选择：$is_servername" >&2; return 0 ;;
            *) echo '请输入 1–6、0 或 Q。' >&2 ;;
        esac
    done
}
sb_manual_sni() {
    local h
    while :; do
        printf '请输入自定义域名（仅检查格式，回车返回上一级，Q 退出脚本）：' >&2
        IFS= read -r h || return 1
        [[ ${h,,} == q ]] && sb_quit
        [[ $h ]] || return 3
        if sb_valid_host "$h"; then
            is_servername=${h,,}
            echo "已选择：$is_servername" >&2
            return 0
        fi
        echo '域名格式错误，请重新输入。' >&2
    done
}
sb_sni_select() {
    local n rc
    while :; do
        printf '%s\n' '【请选择 SNI 方式】' '  1) Reality-SNI-Check' '  2) 大厂指定SNI' '  3) 自定义输入SNI' '  Q) 退出脚本' >&2
        printf '请选择（回车默认 1）：' >&2
        IFS= read -r n || return 1
        case ${n,,} in
            q) sb_quit ;;
            ''|1) sb_sni; return $? ;;
            2) sb_pick_big_sni && return 0
               rc=$?; (( rc == 3 )) || return 1 ;;
            3) sb_manual_sni && return 0
               rc=$?; (( rc == 3 )) || return 1 ;;
            *) echo '请输入 1、2、3 或 Q。' >&2 ;;
        esac
    done
}
sb_choose() {
    local line n h t badge started= seen=' ' i=0 full=0 item
    local noresult=0 choice confirm
    local -a names=() good=() backup=()
    while IFS= read -r line; do
        [[ $line == *'本机最优 SNI 排名'* ]] && { started=1; continue; }
        [[ $started ]] || continue
        read -r n h t badge <<< "$line"
        [[ $n =~ ^[1-6]\)$ && $t =~ ^[0-9]+\.[0-9]+s$ ]] || continue
        sb_valid_host "$h" || continue
        [[ $seen == *" $h "* ]] && continue
        case $badge in
            '[全合规]') good+=("$h $t $badge") ;;
            '[链偏长]'|'[缺h2/x25519]'|'[可用]') backup+=("$h $t $badge") ;;
            *) continue ;;
        esac
        seen+="$h "
        (( ${#good[@]} + ${#backup[@]} == 6 )) && break
    done <<< "$1"
    full=${#good[@]}
    if (( !full && !${#backup[@]} )); then
        noresult=1
        echo '【SNI 检测无可选结果】' >&2
        echo >&2
        printf '%s\n' '  R）大厂指定SNI' '  M）手动输入SNI' '  Q）退出脚本' >&2
    else
        echo '【全合规推荐】' >&2
        (( full )) || echo '  仅有次优候选，请明确选择并确认。' >&2
    fi
    for item in "${good[@]}" "${backup[@]}"; do
        (( i == full )) && echo '【次优候选 · 非全合规】' >&2
        read -r h t badge <<< "$item"
        names+=("$h"); ((++i))
        printf '  %d) %-32s %s  %s\n' "$i" "$h" "$t" "$badge" >&2
    done
    if (( i )); then
        printf '%s\n' '  R) 大厂指定SNI' '  M) 手动填写SNI' '  C) 自定义检测分类' '  T) 重新检测全部分类' '  Q) 退出脚本' >&2
    fi
    while :; do
        if (( full )); then
            printf '请选择 SNI（回车默认选择 1）：' >&2
        elif (( noresult )); then
            printf '\n请选择（回车/R 使用大厂指定SNI）：' >&2
        else
            printf '请选择 SNI（无默认项）：' >&2
        fi
        IFS= read -r n || return 1
        [[ -z $n && $full -gt 0 ]] && n=1
        if (( noresult )); then
            case ${n,,} in
                ''|r) n=r ;;
                m|q) : ;;
                *) echo '请直接回车或输入 R、M、Q。' >&2; continue ;;
            esac
        fi
        choice=0
        case ${n,,} in
            q) sb_quit ;;
            t) sb_categories=''; return 2 ;;
            c) sb_pick_categories || return 1; return 2 ;;
            r) sb_pick_big_sni && return 0
               local rc=$?
               if (( rc == 3 )); then return 3; fi
               return 1 ;;
            m) sb_manual_sni && return 0
               local rc=$?
               (( rc == 3 )) && continue
               return 1 ;;
            [1-6]) (( n <= i )) || continue; choice=$n ;;
            *) echo '请输入有效序号、R 或菜单字母。' >&2; continue ;;
        esac
        if (( choice )); then
            if (( choice > full )); then
                printf '次优候选 %s 未完全合规，仍要使用？[Y/N，Q 退出脚本]：' "${names[choice-1]}" >&2
                IFS= read -r confirm || return 1
                [[ ${confirm,,} == q ]] && sb_quit
                [[ ${confirm,,} == y || ${confirm,,} == yes ]] || continue
            fi
            is_servername=${names[choice-1]}
        fi
        echo "已选择：$is_servername" >&2; return 0
    done
}
sb_pick_categories() {
    local raw key invalid allowed=${sb_allowed:-"cdn cloud tech fin edu media social gaming ecom region"}
    local -a keys=()
    printf '可用分类：%s\n' "$allowed" >&2
    while :; do
        printf '输入分类代码（空格或逗号分隔，回车全部，Q 退出脚本）：' >&2
        IFS= read -r raw || return 1
        raw=${raw,,}; [[ $raw != q ]] || sb_quit
        raw=${raw//，/ }; read -r -a keys <<< "${raw//,/ }"
        sb_categories=''; invalid=''
        for key in "${keys[@]}"; do
            [[ " $allowed " == *" $key "* ]] || { invalid=$key; break; }
            [[ " $sb_categories " == *" $key "* ]] || sb_categories+="${sb_categories:+ }$key"
        done
        [[ $invalid ]] || return 0
        printf '未知分类：%s，请重新输入。\n' "$invalid" >&2
    done
}
sb_sni() {
    local report sb_categories='' sb_allowed='' header rc
    while :; do
        echo "正在检测：${sb_categories:-全部分类}…" >&2
        report=$(sb_check "$sb_categories") || { echo '检测失败，未采用本轮结果。' >&2; report=; }
        header=${report%%$'\n'*}
        if [[ $header == SB_KEYS:* ]]; then sb_allowed=${header#SB_KEYS:}; fi
        while :; do
            sb_choose "$report" && return 0
            rc=$?
            case $rc in 3) continue ;; 2) break ;; *) return 1 ;; esac
        done
    done
}
sb_setup() {
    if [[ ${is_new_protocol,,} == *-tls && ! $is_no_auto_tls ]]; then
        local shared=
        [[ $is_caddy ]] && shared=$is_https_port
        sb_port '请输入 Caddy 对外 HTTPS 端口' "${is_http_port:-80}" "$shared" || return 1
        is_https_port=$REPLY
        if [[ ! $is_caddy ]] && sb_busy 80; then
            sb_port '80 已占用，请指定 HTTP 端口' "$is_https_port" || return 1
            is_http_port=$REPLY
        fi
        sb_port '请输入 sing-box 本地回源端口' "$is_https_port" "" "$is_http_port" || return 1
        [[ $REPLY != "$is_http_port" ]] || { echo '与 HTTP 端口冲突。' >&2; return 1; }
        port=$REPLY
    elif [[ ! $is_use_port ]]; then
        if [[ $sb_auto_port ]]; then
            sb_random_port || return 1
        else
            sb_port '请输入监听端口' || return 1
        fi
        port=$REPLY
    fi
    if [[ ${is_new_protocol,,} == *reality* && ! $is_use_servername ]]; then sb_sni_select || return 1; fi
    return 0
}

sb_sni_manager() {
    case ${1:-test} in
        test) sb_sni && echo "独立检测结束：$is_servername（未修改节点）" ;;
        status|clear) sb_cache_cmd "$1" ;;
        *) echo '用法：sb sni [test|status|clear]' >&2; return 1 ;;
    esac
}
