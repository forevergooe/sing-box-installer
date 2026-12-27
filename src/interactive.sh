# Interactive fork of 233boy/sing-box, 2026-12-27. GPL-3.0.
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
        printf '%s (1-65535，回车/r/rand/random/auto 随机，q 取消): ' "$1" >&2
        IFS= read -r p || return 1
        case ${p,,} in
            q) return 1 ;;
            ''|r|auto|rand|random) sb_random_port "$2" "$4"; return $? ;;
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
sb_busy() {
    local f row addr hex state
    printf -v hex '%04X' "$1"
    for f in /proc/net/tcp /proc/net/tcp6 /proc/net/udp /proc/net/udp6; do
        [[ -r $f ]] || continue
        while read -r row addr row state row; do
            [[ ${addr##*:} == "$hex" && ( $state == 0A || $f == */udp* ) ]] && return 0
        done < "$f"
    done
    [[ $(is_test port_used "$1") ]]
}
# Run in a private working directory. Keep the last valid release for offline use.
sb_prune_cache() {
    local dir=$1 active hash previous f name
    read -r active hash previous < "$dir/current" || return 0
    [[ $active =~ ^[0-9a-f]{40}$ ]] || return 0
    for f in "$dir"/*.sh; do
        name=${f##*/}; name=${name%.sh}
        [[ $name =~ ^[0-9a-f]{40}$ && $name != "$active" && $name != "$previous" ]] || continue
        [[ -f $f && ! -L $f ]] && rm -f -- "$f"
    done
    return 0
}
sb_fetch_checker() (
    local cache="$is_core_dir/cache/reality-sni" file=Reality-SNI-Check.sh
    local previous='' old='' sum='' latest='' digest tmp
    local repo=chnnic/Reality-SNI-Check
    local -a fetch=(curl -fsSLk --connect-timeout 8 --max-time 25 --retry 1)
    mkdir -p -m 700 "$cache" && chmod 700 "$cache" || return 1
    if command -v flock >/dev/null; then
        exec 9>"$cache/.lock" && flock 9 || return 1
    fi
    if [[ -f $cache/current ]]; then
        read -r old sum previous < "$cache/current" || old=''
        if [[ ! $old =~ ^[0-9a-f]{40}$ || ! $sum =~ ^[0-9a-f]{64}$ ]] ||
           ! cp "$cache/$old.sh" "$file" ||
           ! printf '%s  %s\n' "$sum" "$file" | sha256sum -c - >/dev/null 2>&1; then
            old=''
            echo '缓存无效，需重新下载。' >&2
        fi
    fi
    echo '正在检查 Reality-SNI-Check.sh 更新…' >&2
    latest=$("${fetch[@]}" "https://api.github.com/repos/$repo/commits?sha=main&path=$file&per_page=1" | jq -er '.[0].sha') || latest=''
    if [[ $latest =~ ^[0-9a-f]{40}$ ]]; then
        if [[ $latest == "$old" ]]; then
            sb_prune_cache "$cache"
            echo "已是最新版本 ${old:0:8}，使用本地缓存。" >&2
            return 0
        fi
        echo "下载检测脚本 ${latest:0:8}…" >&2
        if "${fetch[@]}" "https://raw.githubusercontent.com/$repo/$latest/$file" -o candidate &&
           bash -n candidate && grep -Fq '本机最优 SNI 排名' candidate &&
           grep -Eq '2\).*run_selected.*CAT_KEYS' candidate && grep -Fq '[全合规]' candidate &&
           digest=$(sha256sum candidate); then
            digest=${digest%% *}
            tmp=$(mktemp "$cache/.new.XXXXXXXX") || return 1
            if cp candidate "$tmp" && mv -f "$tmp" "$cache/$latest.sh" &&
               tmp=$(mktemp "$cache/.meta.XXXXXXXX") && printf '%s %s %s\n' "$latest" "$digest" "$old" > "$tmp" &&
               mv -f "$tmp" "$cache/current"; then
                mv candidate "$file" || return 1
                sb_prune_cache "$cache"
                echo "已更新缓存至 ${latest:0:8}。" >&2
                return 0
            fi
            rm -f -- "$tmp"
        fi
    fi
    [[ $old ]] || return 1
    echo "检查或更新失败，使用已校验缓存 ${old:0:8}。" >&2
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
    unset SNI_HOSTS
    if [[ $1 ]]; then
        bash ./Reality-SNI-Check.sh -c "$1" </dev/null | tee result.log >&2 || exit 1
    else
        printf '2\n\n0\n' | bash ./Reality-SNI-Check.sh | tee result.log >&2 || exit 1
    fi
    cat result.log
)
sb_valid_host() {
    local h=$1
[[ ${#h} -le 253 && $h =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[A-Za-z]{2,63}$ ]]
}
sb_choose() {
    # Original 233boy SNI pool; independent of current test results.
    local -a servername_list=(
        www.amazon.com
        www.ebay.com
        www.paypal.com
        www.cloudflare.com
        dash.cloudflare.com
        aws.amazon.com
    )
    local line n h t badge started= seen=' ' i=0 full=0 item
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
    echo '【全合规推荐】' >&2
    (( full )) || echo '  暂无全合规推荐，不设默认项。' >&2
    for item in "${good[@]}" "${backup[@]}"; do
        (( i == full )) && echo '【次优候选 · 非全合规】' >&2
        read -r h t badge <<< "$item"
        names+=("$h"); ((++i))
        printf '  %d) %-32s %s  %s\n' "$i" "$h" "$t" "$badge" >&2
    done
    echo '  R) 大厂随机SNI' >&2
    (( i )) && echo '  A) 检测结果随机SNI（含次优）' >&2
    printf '%s\n' '  M) 手动填写SNI' '  C) 自定义检测分类' '  T) 重新检测全部分类' '  Q) 取消' >&2
    while :; do
        if (( full )); then
            printf '请选择 SNI（回车默认选择 1）：' >&2
        else
            printf '请选择 SNI（无默认项）：' >&2
        fi
        IFS= read -r n || return 1
        [[ -z $n && $full -gt 0 ]] && n=1
        case ${n,,} in
            q) return 1 ;;
            t) sb_categories=''; return 2 ;;
            c) sb_pick_categories || return 1; return 2 ;;
            r|auto) is_servername=${servername_list[RANDOM % ${#servername_list[@]}]} ;;
            a) (( i )) || { echo '本轮没有可选结果。' >&2; continue; }
               is_servername=${names[RANDOM % i]} ;;
            m) printf '请输入域名（仅检查格式，回车返回）：' >&2
                IFS= read -r h || return 1
                [[ $h ]] || continue
                sb_valid_host "$h" || { echo '域名格式错误，请重新选择。' >&2; continue; }
                is_servername=${h,,} ;;
            [1-6]) (( n <= i )) || continue; is_servername=${names[n-1]} ;;
            *) echo '请输入有效序号或菜单字母。' >&2; continue ;;
        esac
        echo "已选择：$is_servername" >&2; return 0
    done
}
sb_pick_categories() {
    local raw key invalid allowed='cdn cloud tech fin edu media social gaming ecom region'
    local -a keys=()
    printf '%s\n' 'cdn 全球CDN | cloud 云服务 | tech 科技 | fin 金融 | edu 教育' 'media 流媒体 | social 社交 | gaming 游戏 | ecom 电商 | region 区域' >&2
    while :; do
        printf '输入分类代码（空格或逗号分隔，回车全部，q 取消）：' >&2
        IFS= read -r raw || return 1
        raw=${raw,,}; [[ $raw != q ]] || return 1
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
    local report sb_categories='' rc
    while :; do
        echo "正在检测：${sb_categories:-全部分类}…" >&2
        report=$(sb_check "$sb_categories") || { echo '检测失败，已丢弃本轮结果，可重试、随机或手填。' >&2; report=; }
        sb_choose "$report" && return 0
        rc=$?; (( rc == 2 )) || return 1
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
    elif [[ ! $is_use_port || $is_use_port == auto ]]; then
        if [[ $sb_auto_port ]]; then
            sb_random_port || return 1
        else
            sb_port '请输入监听端口' || return 1
        fi
        port=$REPLY
    fi
    if [[ ${is_new_protocol,,} == *reality* ]]; then sb_sni || return 1; fi
    return 0
}
