#!/usr/bin/env bash
PATH=/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin:/usr/local/sbin:~/bin
export PATH

# 镜像来源（默认用本 fork 账号构建的镜像；写回官方：TP_IMAGE_REPO=jonssonyan）
#   TP_IMAGE_REPO=ghcr.io/silin12 bash <(curl -fsSL https://raw.githubusercontent.com/silin12/install-script/main/install_script.sh)
TP_IMAGE_REPO=${TP_IMAGE_REPO:-ghcr.io/silin12}
# 镜像版本标签（默认 v1.0.5：ui / panel / core 三件套都有该 tag，菜单 8/9/10 一键升级即可全升到位）
#   TP_IMAGE_TAG=v1.0.5 bash <(curl -fsSL https://raw.githubusercontent.com/silin12/install-script/main/install_script.sh)
# 盲选（不用记版本号，自动装 GHCR 上已发布的最高版本）：
#   TP_IMAGE_TAG=auto bash <(curl -fsSL https://raw.githubusercontent.com/silin12/install-script/main/install_script.sh)
TP_IMAGE_TAG=${TP_IMAGE_TAG:-v1.0.5}
# 前端镜像单独版本（前端功能（定时备份/恢复等）只在 v1.0.10+ 里，后端/内核仍用 TP_IMAGE_TAG）
#   拉取失败时会自动回落到本机已存在的同 tag 镜像，再不行才退回 TP_IMAGE_TAG
TP_UI_IMAGE_TAG=${TP_UI_IMAGE_TAG:-v1.0.10}
# 安装脚本自身版本（与镜像 tag 解耦：v1.0.5 起，装 Core 时默认自动配 swap）
SCRIPT_VERSION="1.0.5"
# swap 配置（装 Core 时自动执行）：
#   TP_SWAP_SIZE=1024   目标 swap 大小（MB），默认 1024；已有 swap 总量 >= 该值则跳过
#   TP_SWAP_DISABLE=1   跳过 swap 配置
TP_SWAP_SIZE=${TP_SWAP_SIZE:-1024}
TP_SWAP_DISABLE=${TP_SWAP_DISABLE:-0}

# System Required: Debian 10+/Ubuntu 18+/CentOS 7+ (auto-detected at runtime)
# Version: install-script v${SCRIPT_VERSION}; images ${TP_IMAGE_REPO}:${TP_IMAGE_TAG} (panel/core), frontend ${TP_UI_IMAGE_TAG}; latest tags read live from GHCR
# Description: One click Install Trojan Panel server (fork maintained by silin12)
# Author: jonssonyan <https://jonssonyan.com>
# Github: https://github.com/silin12/install-script
# Docs: https://silin12.github.io

init_var() {
  ECHO_TYPE="echo -e"

  package_manager=""
  release=""
  get_arch=""
  can_google=0

  # Docker
  DOCKER_MIRROR='"https://hub-mirror.c.163.com","https://ccr.ccs.tencentyun.com","https://mirror.baidubce.com","https://dockerproxy.com"'

  # Project directory
  TP_DATA="/tpdata/"

  STATIC_HTML="https://github.com/trojanpanel/install-script/releases/download/v1.0/html.tar.gz"

  # Web
  WEB_PATH="/tpdata/web/"

  # Cert
  CERT_PATH="/tpdata/cert/"
  DOMAIN_FILE="/tpdata/domain.lock"
  domain=""
  crt_path=""
  key_path=""

  # Caddy2
  CADDY_DATA="/tpdata/caddy/"
  CADDY_CONFIG="${CADDY_DATA}config.json"
  CADDY_LOG="${CADDY_DATA}logs/"
  CADDY_CERT_DIR="${CERT_PATH}certificates/acme-v02.api.letsencrypt.org-directory/"
  caddy_port=80
  caddy_remote_port=8863
  your_email=""
  ssl_option=1
  ssl_module_type=1
  ssl_module="acme"

  # Nginx
  NGINX_DATA="/tpdata/nginx/"
  NGINX_CONFIG="${NGINX_DATA}default.conf"
  nginx_port=80
  nginx_remote_port=8863
  nginx_https=1

  # MariaDB
  MARIA_DATA="/tpdata/mariadb/"
  mariadb_ip="127.0.0.1"
  mariadb_port=9507
  mariadb_user="root"
  mariadb_pas=""

  # Redis
  REDIS_DATA="/tpdata/redis/"
  redis_host="127.0.0.1"
  redis_port=6378
  redis_pass=""

  # Trojan Panel Frontend
  TROJAN_PANEL_UI_DATA="/tpdata/trojan-panel-ui/"
  # Nginx
  UI_NGINX_DATA="${TROJAN_PANEL_UI_DATA}nginx/"
  UI_NGINX_CONFIG="${UI_NGINX_DATA}default.conf"
  trojan_panel_ui_port=8888
  ui_https=1
  trojan_panel_ip="127.0.0.1"
  trojan_panel_server_port=8081

  # Trojan Panel Backend
  TROJAN_PANEL_DATA="/tpdata/trojan-panel/"
  TROJAN_PANEL_WEBFILE="${TROJAN_PANEL_DATA}webfile/"
  TROJAN_PANEL_LOGS="${TROJAN_PANEL_DATA}logs/"
  TROJAN_PANEL_CONFIG="${TROJAN_PANEL_DATA}config/"
  trojan_panel_config_path="${TROJAN_PANEL_DATA}config/config.ini"
  trojan_panel_port=8081

  # Trojan Panel Core
  TROJAN_PANEL_CORE_DATA="/tpdata/trojan-panel-core/"
  TROJAN_PANEL_CORE_LOGS="${TROJAN_PANEL_CORE_DATA}logs/"
  TROJAN_PANEL_CORE_CONFIG="${TROJAN_PANEL_CORE_DATA}config/"
  trojan_panel_core_config_path="${TROJAN_PANEL_CORE_DATA}config/config.ini"
  database="trojan_panel_db"
  account_table="account"
  grpc_port=8100
  trojan_panel_core_port=8082

  # Version (latest 由 refresh_latest_versions 实时从 GHCR 拉取)
  trojan_panel_ui_current_version=""
  trojan_panel_ui_latest_version="${TP_IMAGE_TAG}"
  trojan_panel_current_version=""
  trojan_panel_latest_version="${TP_IMAGE_TAG}"
  trojan_panel_core_current_version=""
  trojan_panel_core_latest_version="${TP_IMAGE_TAG}"

  # SQL
  sql_215="alter table account change validity_period preset_expire int unsigned default 0 not null comment '预设过期时长';alter table account add preset_quota bigint default 0 not null comment '预设配额' after preset_expire;update account set preset_quota = quota where last_login_time = 0;update account set quota = 0 where last_login_time = 0;alter table node add priority int default 100 not null comment '优先级' after port;INSERT INTO casbin_rule (p_type, v0, v1, v2, v3, v4, v5) VALUES ('p', 'sysadmin', '/api/account/clashSubscribeForSb', 'GET', 'default', 'default', 'default');alter table node_hysteria add server_name varchar(64) default '' not null comment '用于验证服务端证书的 hostname' after down_mbps;alter table node_hysteria add insecure tinyint(1) default 0 not null comment '忽略一切证书错误' after server_name;alter table node_hysteria add fast_open tinyint(1) default 0 not null comment '启用 Fast Open (降低连接建立延迟)' after insecure;"
  sql_230="CREATE TABLE node_hysteria2 ( id bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '自增主键', obfs_password varchar(64) NOT NULL DEFAULT '' COMMENT '混淆密码', up_mbps int(10) NOT NULL DEFAULT '100' COMMENT '单客户端最大上传速度 单位:Mbps', down_mbps int(10) NOT NULL DEFAULT '100' COMMENT '单客户端最大下载速度 单位:Mbps', server_name varchar(64) NOT NULL DEFAULT '' COMMENT '用于验证服务端证书的 hostname', insecure tinyint(1) NOT NULL DEFAULT '0' COMMENT '忽略一切证书错误', create_time datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间', update_time datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间', PRIMARY KEY (id) ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='Hysteria2节点';INSERT INTO node_type (id, name, create_time, update_time) VALUES (5, 'hysteria2', '2022-04-01 00:00:00', '2022-04-01 00:00:00');"
}

echo_content() {
  case $1 in
  "red")
    ${ECHO_TYPE} "\033[31m$2\033[0m"
    ;;
  "green")
    ${ECHO_TYPE} "\033[32m$2\033[0m"
    ;;
  "yellow")
    ${ECHO_TYPE} "\033[33m$2\033[0m"
    ;;
  "blue")
    ${ECHO_TYPE} "\033[34m$2\033[0m"
    ;;
  "purple")
    ${ECHO_TYPE} "\033[35m$2\033[0m"
    ;;
  "skyBlue")
    ${ECHO_TYPE} "\033[36m$2\033[0m"
    ;;
  "white")
    ${ECHO_TYPE} "\033[37m$2\033[0m"
    ;;
  esac
}

mkdir_tools() {
  # Project directory
  mkdir -p ${TP_DATA}

  # Web
  mkdir -p ${WEB_PATH}

  # Cert
  mkdir -p ${CERT_PATH}
  touch ${DOMAIN_FILE}

  # Caddy2
  mkdir -p ${CADDY_DATA}
  touch ${CADDY_CONFIG}
  mkdir -p ${CADDY_LOG}

  # Nginx
  mkdir -p ${NGINX_DATA}
  touch ${NGINX_CONFIG}

  # MariaDB
  mkdir -p ${MARIA_DATA}

  # Redis
  mkdir -p ${REDIS_DATA}

  # Trojan Panel Frontend
  mkdir -p ${TROJAN_PANEL_UI_DATA}
  # Nginx
  mkdir -p ${UI_NGINX_DATA}
  touch ${UI_NGINX_CONFIG}

  # Trojan Panel Backend
  mkdir -p ${TROJAN_PANEL_DATA}
  mkdir -p ${TROJAN_PANEL_LOGS}

  # Trojan Panel Core
  mkdir -p ${TROJAN_PANEL_CORE_DATA}
  mkdir -p ${TROJAN_PANEL_CORE_LOGS}
}

can_connect() {
  ping -c2 -i0.3 -W1 "$1" &>/dev/null
  if [[ "$?" == "0" ]]; then
    return 0
  else
    return 1
  fi
}

# query .ini configuration file information
get_ini_value() {
  local config_file="$1"
  local key="$2"
  local section=""
  local section_flag=0

  # split group and key names
  IFS='.' read -r group_name key_name <<<"$key"

  while IFS='=' read -r name val; do
    # processing section name
    if [[ $name =~ ^\[(.*)\]$ ]]; then
      section="${BASH_REMATCH[1]}"
      if [[ $section == $group_name ]]; then
        section_flag=1
      else
        section_flag=0
      fi
      continue
    fi

    # extract the value of the configuration item
    if [[ $section_flag -eq 1 && $name == $key_name ]]; then
      echo "$val"
      return
    fi
  done <"$config_file"
}

# Version number comparison greater than or equal to
version_ge() {
  local v1=${1#v}
  local v2=${2#v}

  local v1_parts=(${v1//./ })
  local v2_parts=(${v2//./ })

  for ((i = 0; i < 3; i++)); do
    if ((${v1_parts[i]} < ${v2_parts[i]})); then
      echo false
      return 0
    elif ((${v1_parts[i]} > ${v2_parts[i]})); then
      echo true
      return 0
    fi
  done
  echo true
}

check_sys() {
  if [[ $(command -v yum) ]]; then
    package_manager='yum'
  elif [[ $(command -v dnf) ]]; then
    package_manager='dnf'
  elif [[ $(command -v apt) ]]; then
    package_manager='apt'
  elif [[ $(command -v apt-get) ]]; then
    package_manager='apt-get'
  fi

  if [[ -z "${package_manager}" ]]; then
    echo_content red "The system is not currently supported"
    exit 0
  fi

  # os-release based detection (preferred, distro version agnostic)
  if [[ -z "${release}" && -f "/etc/os-release" ]]; then
    if grep -qiE '^ID="?(ubuntu|linuxmint|pop)"?' /etc/os-release || grep -qiE '^ID_LIKE=.*(ubuntu|debian)' /etc/os-release; then
      release="ubuntu"
    elif grep -qiE '^ID="?(debian|raspbian)"?' /etc/os-release || grep -qiE '^ID_LIKE=.*debian' /etc/os-release; then
      release="debian"
    elif grep -qiE '^ID="?(centos|rocky|almalinux|fedora|rhel|ol|openeuler)"?' /etc/os-release || grep -qiE '^ID_LIKE=.*(rhel|centos|fedora)' /etc/os-release; then
      release="centos"
    fi
  fi

  if [[ -n $(find /etc -name "redhat-release") ]] || grep </proc/version -q -i "centos"; then
    release="centos"
  elif grep </etc/issue -q -i "debian" && [[ -f "/etc/issue" ]] || grep </etc/issue -q -i "debian" && [[ -f "/proc/version" ]]; then
    release="debian"
  elif grep </etc/issue -q -i "ubuntu" && [[ -f "/etc/issue" ]] || grep </etc/issue -q -i "ubuntu" && [[ -f "/proc/version" ]]; then
    release="ubuntu"
  fi

  if [[ -z "${release}" ]]; then
    echo_content red "The operating system only supports CentOS 7+/Ubuntu 18+/Debian 10+ (could not detect distro from /etc/os-release, current release=\"${release}\")"
    exit 0
  fi

  if [[ $(arch) =~ ("x86_64"|"amd64"|"arm64"|"aarch64"|"arm"|"s390x") ]]; then
    get_arch=$(arch)
  fi

  if [[ -z "${get_arch}" ]]; then
    echo_content red "The processor architecture only supports amd64/arm64/arm/s390x"
    exit 0
  fi

  can_connect www.google.com
  [[ "$?" == "0" ]] && can_google=1
}

depend_install() {
  if [[ "${package_manager}" != 'yum' && "${package_manager}" != 'dnf' ]]; then
    ${package_manager} update -y
  fi
  ${package_manager} install -y \
    curl \
    wget \
    tar \
    lsof \
    systemd
}

# Install Docker
install_docker() {
  if [[ ! $(docker -v 2>/dev/null) ]]; then
    echo_content green "---> Install Docker"

    # turn off firewall
    if [[ "${release}" == "centos" ]]; then
      systemctl disable firewalld
    elif [[ "${release}" == "debian" || "${release}" == "ubuntu" ]]; then
      sudo ufw disable
    fi

    # set time zone
    timedatectl set-timezone Asia/Shanghai

    if [[ ${can_google} == 0 ]]; then
      sh <(curl -sL https://get.docker.com) --mirror Aliyun
      mkdir -p /etc/docker &&
        cat >/etc/docker/daemon.json <<EOF
{
  "registry-mirrors":[${DOCKER_MIRROR}],
  "log-driver":"json-file",
  "log-opts":{
      "max-size":"50m",
      "max-file":"3"
  }
}
EOF
    else
      sh <(curl -sL https://get.docker.com)
      mkdir -p /etc/docker &&
        cat >/etc/docker/daemon.json <<EOF
{
  "log-driver":"json-file",
  "log-opts":{
      "max-size":"50m",
      "max-file":"3"
  }
}
EOF
    fi

    systemctl enable docker &&
      systemctl restart docker

    if [[ $(docker -v 2>/dev/null) ]]; then
      echo_content skyBlue "---> Docker installation completed"
    else
      echo_content red "---> Docker installation failed"
      exit 0
    fi
  else
    echo_content skyBlue "---> You have installed Docker"
  fi
}

# Custom Settings Certificate
install_custom_cert() {
  if [[ -z "$(cat "${DOMAIN_FILE}")" ]]; then
    while read -r -p "Please enter the file path of the .crt certificate (required): " crt_path; do
      if [[ -z "${crt_path}" ]]; then
        echo_content red "Path cannot be empty"
      else
        if [[ ! -f "${crt_path}" ]]; then
          echo_content red "The file path for the .crt certificate does not exist"
        else
          cp "${crt_path}" "${CERT_PATH}$1.crt"
          break
        fi
      fi
    done
    while read -r -p "Please enter the file path of the .key certificate (required): " key_path; do
      if [[ -z "${key_path}" ]]; then
        echo_content red "Path cannot be empty"
      else
        if [[ ! -f "${key_path}" ]]; then
          echo_content red "The file path for the .key certificate does not exist"
        else
          cp "${key_path}" "${CERT_PATH}$1.key"
          break
        fi
      fi
    done
    cat >${DOMAIN_FILE} <<EOF
$1
EOF
    echo_content red "\n=============================================================="
    echo_content skyBlue "---> Custom settings certificate installation completed"
    echo_content yellow "Certificate Directory: ${CERT_PATH}"
    echo_content red "\n=============================================================="
  fi
}

# Caddy2 https custom settings certificate configuration file
caddy2_https_config() {
  domain=$1
  cat >${CADDY_CONFIG} <<EOF
{
    "admin":{
        "disabled":true
    },
    "logging":{
        "logs":{
            "default":{
                "writer":{
                    "output":"file",
                    "filename":"${CADDY_LOG}error.log"
                },
                "level":"ERROR"
            }
        }
    },
    "storage":{
        "module":"file_system",
        "root":"${CERT_PATH}"
    },
    "apps":{
        "http":{
            "http_port": ${caddy_port},
            "servers":{
                "srv0":{
                    "listen":[
                        ":${caddy_port}"
                    ],
                    "routes":[
                        {
                            "match":[
                                {
                                    "host":[
                                        "${domain}"
                                    ]
                                }
                            ],
                            "handle":[
                                {
                                    "handler":"static_response",
                                    "headers":{
                                        "Location":[
                                            "https://{http.request.host}:${caddy_remote_port}{http.request.uri}"
                                        ]
                                    },
                                    "status_code":301
                                }
                            ]
                        }
                    ]
                },
                "srv1":{
                    "listen":[
                        ":${caddy_remote_port}"
                    ],
                    "routes":[
                        {
                            "handle":[
                                {
                                    "handler":"subroute",
                                    "routes":[
                                        {
                                            "match":[
                                                {
                                                    "host":[
                                                        "${domain}"
                                                    ]
                                                }
                                            ],
                                            "handle":[
                                                {
                                                    "handler":"file_server",
                                                    "root":"${WEB_PATH}",
                                                    "index_names":[
                                                        "index.html",
                                                        "index.htm"
                                                    ]
                                                }
                                            ],
                                            "terminal":true
                                        }
                                    ]
                                }
                            ]
                        }
                    ],
                    "tls_connection_policies":[
                        {
                            "match":{
                                "sni":[
                                    "${domain}"
                                ]
                            }
                        }
                    ],
                    "automatic_https":{
                        "disable":true
                    }
                }
            }
        },
        "tls":{
            "certificates":{
                "automate":[
                    "${domain}"
                ],
                "load_files":[
                    {
                        "certificate":"${CADDY_CERT_DIR}${domain}/${domain}.crt",
                        "key":"${CADDY_CERT_DIR}${domain}/${domain}.key"
                    }
                ]
            },
            "automation":{
                "policies":[
                    {
                        "issuers":[
                            {
                                "module":"${ssl_module}",
                                "email":"${your_email}"
                            }
                        ]
                    }
                ]
            }
        }
    }
}
EOF
}

# Caddy2 https automatic application and renewal certificate configuration file
caddy2_https_auto_config() {
  domain=$1
  cat >${CADDY_CONFIG} <<EOF
{
    "admin":{
        "disabled":true
    },
    "logging":{
        "logs":{
            "default":{
                "writer":{
                    "output":"file",
                    "filename":"${CADDY_LOG}error.log"
                },
                "level":"ERROR"
            }
        }
    },
    "storage":{
        "module":"file_system",
        "root":"${CERT_PATH}"
    },
    "apps":{
        "http":{
            "http_port": ${caddy_port},
            "servers":{
                "srv0":{
                    "listen":[
                        ":${caddy_port}"
                    ],
                    "routes":[
                        {
                            "match":[
                                {
                                    "host":[
                                        "${domain}"
                                    ]
                                }
                            ],
                            "handle":[
                                {
                                    "handler":"static_response",
                                    "headers":{
                                        "Location":[
                                            "https://{http.request.host}:${caddy_remote_port}{http.request.uri}"
                                        ]
                                    },
                                    "status_code":301
                                }
                            ]
                        }
                    ]
                },
                "srv1":{
                    "listen":[
                        ":${caddy_remote_port}"
                    ],
                    "routes":[
                        {
                            "handle":[
                                {
                                    "handler":"subroute",
                                    "routes":[
                                        {
                                            "match":[
                                                {
                                                    "host":[
                                                        "${domain}"
                                                    ]
                                                }
                                            ],
                                            "handle":[
                                                {
                                                    "handler":"file_server",
                                                    "root":"${WEB_PATH}",
                                                    "index_names":[
                                                        "index.html",
                                                        "index.htm"
                                                    ]
                                                }
                                            ],
                                            "terminal":true
                                        }
                                    ]
                                }
                            ]
                        }
                    ],
                    "tls_connection_policies":[
                        {
                            "match":{
                                "sni":[
                                    "${domain}"
                                ]
                            }
                        }
                    ],
                    "automatic_https":{
                        "disable":true
                    }
                }
            }
        },
        "tls":{
            "certificates":{
                "automate":[
                    "${domain}"
                ]
            },
            "automation":{
                "policies":[
                    {
                        "issuers":[
                            {
                                "module":"${ssl_module}",
                                "email":"${your_email}"
                            }
                        ]
                    }
                ]
            }
        }
    }
}
EOF
}

# Install Caddy2
install_caddy2() {
  if [[ -z $(docker ps -a -q -f "name=^trojan-panel-caddy$") ]]; then
    echo_content green "---> Install Caddy2+https"

    wget --no-check-certificate -O ${WEB_PATH}html.tar.gz -N ${STATIC_HTML} &&
      tar -zxvf ${WEB_PATH}html.tar.gz -k -C ${WEB_PATH}

    read -r -p "Please enter the port of Caddy2 (default: 80): " caddy_port
    [[ -z "${caddy_port}" ]] && caddy_port=80
    read -r -p "Please enter the forwarding port of Caddy2 (default: 8863): " caddy_remote_port
    [[ -z "${caddy_remote_port}" ]] && caddy_remote_port=8863

    echo_content yellow "Tip: Please confirm that the domain name has been resolved to this machine, otherwise the installation may fail"
    while read -r -p "Please enter your domain name (required): " domain; do
      if [[ -z "${domain}" ]]; then
        echo_content red "Domain name cannot be empty"
      else
        break
      fi
    done

    read -r -p "Please enter your email (optional): " your_email

    while read -r -p "Please choose the way to set up the certificate? (1/automatically apply for and renew the certificate 2/manually set the certificate path default: 1: " ssl_option; do
      if [[ -z ${ssl_option} || ${ssl_option} == 1 ]]; then
        while read -r -p "Please choose the way to apply for the certificate (1/acme 2/zerossl default: 1: " ssl_module_type; do
          if [[ -z "${ssl_module_type}" || ${ssl_module_type} == 1 ]]; then
            ssl_module="acme"
            CADDY_CERT_DIR="${CERT_PATH}certificates/acme-v02.api.letsencrypt.org-directory/"
            break
          elif [[ ${ssl_module_type} == 2 ]]; then
            ssl_module="zerossl"
            CADDY_CERT_DIR="${CERT_PATH}certificates/acme.zerossl.com-v2-dv90/"
            break
          else
            echo_content red "Cannot enter other characters except 1 and 2"
          fi
        done
        caddy2_https_auto_config "${domain}"
        break
      elif [[ ${ssl_option} == 2 ]]; then
        install_custom_cert "${domain}"
        caddy2_https_config "${domain}"
        break
      else
        echo_content red "Cannot enter other characters except 1 and 2"
      fi
    done

    # Caddy2 temporary listening port for automatic certificate application
    if [[ -n $(lsof -i:${caddy_port},${caddy_remote_port} -t) ]]; then
      kill -9 "$(lsof -i:${caddy_port},${caddy_remote_port} -t)"
    fi

    docker pull caddy:2.6.2 &&
      docker run -d --name trojan-panel-caddy --restart always \
        --network=host \
        -v "${CADDY_CONFIG}":"${CADDY_CONFIG}" \
        -v ${CERT_PATH}:"${CADDY_CERT_DIR}${domain}/" \
        -v ${WEB_PATH}:${WEB_PATH} \
        -v ${CADDY_LOG}:${CADDY_LOG} \
        caddy:2.6.2 caddy run --config ${CADDY_CONFIG}

    cat >${DOMAIN_FILE} <<EOF
${domain}
EOF

    if [[ -n $(docker ps -q -f "name=^trojan-panel-caddy$" -f "status=running") ]]; then
      echo_content red "\n=============================================================="
      echo_content skyBlue "---> Caddy2+https installation completed"
      echo_content yellow "Certificate Directory: ${CERT_PATH}"
      echo_content red "\n=============================================================="
    else
      echo_content red "---> Caddy2+https installation fails or runs abnormally, please try to repair or uninstall and reinstall"
      exit 0
    fi
  else
    echo_content skyBlue "---> You have installed Caddy2+https"
  fi
}

# Nginx http configuration file
nginx_http_config() {
  cat >${NGINX_CONFIG} <<-EOF
server {
    listen       ${nginx_port};
    server_name  localhost;

    location / {
        root   ${WEB_PATH};
        index  index.html index.htm;
    }

    error_page  497               http://\$host:${nginx_port}\$request_uri;

    error_page   500 502 503 504  /50x.html;
    location = /50x.html {
        root   /usr/share/nginx/html;
    }
}
EOF
}

# Nginx https configuration file
nginx_https_config() {
  domain=$1
  cat >${NGINX_CONFIG} <<-EOF
server {
    listen ${nginx_port};
    server_name localhost;

    return 301 http://\$host:${nginx_remote_port}\$request_uri;
}

server {
    listen       ${nginx_remote_port} ssl;
    server_name  localhost;

    # force ssl
    ssl on;
    ssl_certificate      ${CERT_PATH}${domain}.crt;
    ssl_certificate_key  ${CERT_PATH}${domain}.key;
    # cache validity period
    ssl_session_timeout  5m;
    # secure link optional encryption protocol
    ssl_protocols  TLSv1.2 TLSv1.3;
    # encryption algorithm
    ssl_ciphers  ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE:ECDH:AES:HIGH:!NULL:!aNULL:!MD5:!ADH:!RC4;
    # use server-side preferred algorithm
    ssl_prefer_server_ciphers  on;

    #access_log  /var/log/nginx/host.access.log  main;

    location / {
        root   ${WEB_PATH};
        index  index.html index.htm;
    }

    #error_page  404              /404.html;
    #497 http->https
    error_page  497               https://\$host:${nginx_remote_port}\$request_uri;

    # redirect server error pages to the static page /50x.html
    #
    error_page   500 502 503 504  /50x.html;
    location = /50x.html {
        root   /usr/share/nginx/html;
    }
}
EOF
}

# Install Nginx
install_nginx() {
  if [[ -z $(docker ps -a -q -f "name=^trojan-panel-nginx$") ]]; then
    echo_content green "---> Install Nginx"

    wget --no-check-certificate -O ${WEB_PATH}html.tar.gz -N ${STATIC_HTML} &&
      tar -zxvf ${WEB_PATH}html.tar.gz -k -C ${WEB_PATH}

    read -r -p "Please enter the port of Nginx (default: 80): " nginx_port
    [[ -z "${nginx_port}" ]] && nginx_port=80
    read -r -p "Please enter the forwarding port of Nginx (default: 8863): " nginx_remote_port
    [[ -z "${nginx_remote_port}" ]] && nginx_remote_port=8863

    while read -r -p "Please choose whether to enable https in Nginx? (0/off 1/on default: 1): " nginx_https; do
      if [[ -z ${nginx_https} || ${nginx_https} == 1 ]]; then
        install_custom_cert "custom_cert"
        nginx_https_config "custom_cert"
        break
      elif [[ ${nginx_https} == 0 ]]; then
        nginx_http_config
        break
      else
        echo_content red "Cannot enter other characters except 1 and 2"
      fi
    done

    docker pull nginx:1.20-alpine &&
      docker run -d --name trojan-panel-nginx --restart always \
        --network=host \
        -v "${NGINX_CONFIG}":"/etc/nginx/conf.d/default.conf" \
        -v ${CERT_PATH}:${CERT_PATH} \
        -v ${WEB_PATH}:${WEB_PATH} \
        nginx:1.20-alpine

    if [[ -n $(docker ps -q -f "name=^trojan-panel-nginx$" -f "status=running") ]]; then
      echo_content skyBlue "---> Nginx installation completed"
    else
      echo_content red "---> Nginx installation fails or runs abnormally, please try to repair or uninstall and reinstall"
      exit 0
    fi
  else
    echo_content skyBlue "---> You have installed Nginx"
  fi
}

# Install a web server
install_reverse_proxy() {
  if [[ -z $(docker ps -a -q -f "name=^trojan-panel-caddy$|^trojan-panel-nginx$") ]]; then
    echo_content green "---> Install a web server"

    while :; do
      echo_content yellow "1. Install Caddy2+https (recommend)"
      echo_content yellow "2. Install Nginx"
      echo_content yellow "3. Not install"
      read -r -p "Please select (default: 1): " whether_install_reverse_proxy
      [[ -z "${whether_install_reverse_proxy}" ]] && whether_install_reverse_proxy=1

      case ${whether_install_reverse_proxy} in
      1)
        install_caddy2
        break
        ;;
      2)
        install_nginx
        break
        ;;
      3)
        break
        ;;
      *)
        echo_content red "No such option"
        continue
        ;;
      esac
    done

    echo_content skyBlue "---> Web server installation completed"
  fi
}

# Set certificate
install_cert() {
  if [[ -z "$(cat "${DOMAIN_FILE}")" ]]; then
    echo_content green "---> Set certificate"

    while :; do
      echo_content yellow "1. Custom certificate"
      echo_content yellow "2. Not set"
      read -r -p "Please select (default: 1): " whether_install_cert
      [[ -z "${whether_install_cert}" ]] && whether_install_cert=1

      case ${whether_install_cert} in
      1)
        install_custom_cert "custom_cert"
        break
        ;;
      2)
        break
        ;;
      *)
        echo_content red "No such option"
        continue
        ;;
      esac
    done

    echo_content green "---> Certificate setup completed"
  fi
}

# Install MariaDB
install_mariadb() {
  if [[ -z $(docker ps -a -q -f "name=^trojan-panel-mariadb$") ]]; then
    echo_content green "---> Install MariaDB"

    read -r -p "Please enter the port of MariaDB (default: 9507): " mariadb_port
    [[ -z "${mariadb_port}" ]] && mariadb_port=9507
    read -r -p "Please enter the username of MariaDB (default: root): " mariadb_user
    [[ -z "${mariadb_user}" ]] && mariadb_user="root"
    while read -r -p "Please enter the password of MariaDB (required): " mariadb_pas; do
      if [[ -z "${mariadb_pas}" ]]; then
        echo_content red "Password can not be empty"
      else
        break
      fi
    done

    if [[ "${mariadb_user}" == "root" ]]; then
      docker pull mariadb:10.7.3 &&
        docker run -d --name trojan-panel-mariadb --restart always \
          --network=host \
          -e MYSQL_DATABASE="trojan_panel_db" \
          -e MYSQL_ROOT_PASSWORD="${mariadb_pas}" \
          -e TZ=Asia/Shanghai \
          mariadb:10.7.3 \
          --port ${mariadb_port} \
          --character-set-server=utf8mb4 \
          --collation-server=utf8mb4_unicode_ci
    else
      docker pull mariadb:10.7.3 &&
        docker run -d --name trojan-panel-mariadb --restart always \
          --network=host \
          -e MYSQL_DATABASE="trojan_panel_db" \
          -e MYSQL_ROOT_PASSWORD="${mariadb_pas}" \
          -e MYSQL_USER="${mariadb_user}" \
          -e MYSQL_PASSWORD="${mariadb_pas}" \
          -e TZ=Asia/Shanghai \
          mariadb:10.7.3 \
          --port ${mariadb_port} \
          --character-set-server=utf8mb4 \
          --collation-server=utf8mb4_unicode_ci
    fi

    if [[ -n $(docker ps -q -f "name=^trojan-panel-mariadb$" -f "status=running") ]]; then
      echo_content skyBlue "---> MariaDB installation completed"
      echo_content yellow "---> The MariaDB password of root (please keep it safe): ${mariadb_pas}"
      if [[ "${mariadb_user}" != "root" ]]; then
        echo_content yellow "---> The MariaDB password of ${mariadb_user} (please keep it safe): ${mariadb_pas}"
      fi
    else
      echo_content red "---> MariaDB installation fails or runs abnormally, please try to repair or uninstall and reinstall"
      exit 0
    fi
  else
    echo_content skyBlue "---> You have installed MariaDB"
  fi
}

# Install Redis
install_redis() {
  if [[ -z $(docker ps -a -q -f "name=^trojan-panel-redis$") ]]; then
    echo_content green "---> Install Redis"

    read -r -p "Please enter the port of Redis (default: 6378): " redis_port
    [[ -z "${redis_port}" ]] && redis_port=6378
    while read -r -p "Please enter the Redis password (required): " redis_pass; do
      if [[ -z "${redis_pass}" ]]; then
        echo_content red "Password can not be empty"
      else
        break
      fi
    done

    docker pull redis:6.2.7 &&
      docker run -d --name trojan-panel-redis --restart always \
        --network=host \
        redis:6.2.7 \
        redis-server --requirepass "${redis_pass}" --port "${redis_port}"

    if [[ -n $(docker ps -q -f "name=^trojan-panel-redis$" -f "status=running") ]]; then
      echo_content skyBlue "---> Redis installation completed"
      echo_content yellow "---> Redis password (please keep it safe): ${redis_pass}"
    else
      echo_content red "---> Redis installation fails or runs abnormally, please try to repair or uninstall and reinstall"
      exit 0
    fi
  else
    echo_content skyBlue "---> You have installed Redis"
  fi
}

# Trojan Panel Frontend Nginx http configuration file
ui_http_config() {
  cat >${UI_NGINX_CONFIG} <<-EOF
server {
    listen       ${trojan_panel_ui_port};
    server_name  localhost;

    location / {
        root   ${TROJAN_PANEL_UI_DATA};
        index  index.html index.htm;
    }

    location /api {
        proxy_pass http://${trojan_panel_ip}:${trojan_panel_server_port};
    }

    # 通讯防火墙/白名单 sidecar（由 dbguard-install.sh 在本机 127.0.0.1:8899 提供）
    location /dbguard/ {
        proxy_pass http://127.0.0.1:8899/;
        proxy_read_timeout 30s;
    }

    # 定时备份 sidecar（本机 127.0.0.1:8898）
    location /backup/ {
        proxy_pass http://127.0.0.1:8898/;
        client_max_body_size 200m;
        proxy_request_buffering off;
        proxy_read_timeout 1800s;
        proxy_send_timeout 1800s;
    }

    location /backup-pull/ {
        proxy_pass http://127.0.0.1:8898/pull/;
        proxy_read_timeout 300s;
    }

    error_page  497               http://\$host:${trojan_panel_ui_port}\$request_uri;

    error_page   500 502 503 504  /50x.html;
    location = /50x.html {
        root   /usr/share/nginx/html;
    }
}
EOF
}

# Trojan Panel Frontend Nginx https configuration file
ui_https_config() {
  cat >${UI_NGINX_CONFIG} <<-EOF
server {
    listen       ${trojan_panel_ui_port} ssl;
    server_name  localhost;

    # force ssl
    ssl on;
    ssl_certificate      ${CERT_PATH}${domain}.crt;
    ssl_certificate_key  ${CERT_PATH}${domain}.key;
    # cache validity period
    ssl_session_timeout  5m;
    # secure link optional encryption protocol
    ssl_protocols  TLSv1.2 TLSv1.3;
    # encryption algorithm
    ssl_ciphers  ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE:ECDH:AES:HIGH:!NULL:!aNULL:!MD5:!ADH:!RC4;
    # use server-side preferred algorithm
    ssl_prefer_server_ciphers  on;

    #access_log  /var/log/nginx/host.access.log  main;

    location / {
        root   ${TROJAN_PANEL_UI_DATA};
        index  index.html index.htm;
    }

    location /api {
        proxy_pass http://${trojan_panel_ip}:${trojan_panel_server_port};
    }

    # 通讯防火墙/白名单 sidecar（由 dbguard-install.sh 在本机 127.0.0.1:8899 提供）
    location /dbguard/ {
        proxy_pass http://127.0.0.1:8899/;
        proxy_read_timeout 30s;
    }

    # 定时备份 sidecar（本机 127.0.0.1:8898）
    location /backup/ {
        proxy_pass http://127.0.0.1:8898/;
        client_max_body_size 200m;
        proxy_request_buffering off;
        proxy_read_timeout 1800s;
        proxy_send_timeout 1800s;
    }

    location /backup-pull/ {
        proxy_pass http://127.0.0.1:8898/pull/;
        proxy_read_timeout 300s;
    }

    #error_page  404              /404.html;
    #497 http->https
    error_page  497               https://\$host:${trojan_panel_ui_port}\$request_uri;

    # redirect server error pages to the static page /50x.html
    #
    error_page   500 502 503 504  /50x.html;
    location = /50x.html {
        root   /usr/share/nginx/html;
    }
}
EOF
}

# 拉前端镜像：GHCR 拉不到就用手上已有的同 tag，最后才回落到 TP_IMAGE_TAG
ui_pull_or_local() {
  if docker pull "${TP_IMAGE_REPO}/trojan-panel-ui:${TP_UI_IMAGE_TAG}" >/dev/null 2>&1; then
    echo_content skyBlue "---> Frontend image ${TP_UI_IMAGE_TAG} pulled"
    return 0
  fi
  if docker image inspect "${TP_IMAGE_REPO}/trojan-panel-ui:${TP_UI_IMAGE_TAG}" >/dev/null 2>&1; then
    echo_content yellow "---> Pull ${TP_UI_IMAGE_TAG} failed, using the local image"
    return 0
  fi
  echo_content red "---> ${TP_UI_IMAGE_TAG} not available on GHCR and no local copy, fallback to ${TP_IMAGE_TAG}"
  TP_UI_IMAGE_TAG="${TP_IMAGE_TAG}"
  docker pull "${TP_IMAGE_REPO}/trojan-panel-ui:${TP_UI_IMAGE_TAG}" >/dev/null 2>&1
}

# Install Trojan Panel Frontend
install_trojan_panel_ui() {
  if [[ -z $(docker ps -a -q -f "name=^trojan-panel-ui$") ]]; then
    echo_content green "---> Install Trojan Panel Frontend"

    read -r -p "Please enter the IP address of the Trojan Panel Backend (default: local host): " trojan_panel_ip
    [[ -z "${trojan_panel_ip}" ]] && trojan_panel_ip="127.0.0.1"
    read -r -p "Please enter the service port of the Trojan Panel Backend (default: 8081): " trojan_panel_server_port
    [[ -z "${trojan_panel_server_port}" ]] && trojan_panel_server_port=8081

    read -r -p "Please enter the port of the Trojan Panel Frontend (default: 8888): " trojan_panel_ui_port
    [[ -z "${trojan_panel_ui_port}" ]] && trojan_panel_ui_port="8888"
    while read -r -p "Please choose whether to enable https on the Trojan Panel Frontend? (0/off 1/on default: 1): " ui_https; do
      if [[ -z ${ui_https} || ${ui_https} == 1 ]]; then
        install_custom_cert "custom_cert"
        domain=$(cat "${DOMAIN_FILE}")
        ui_https_config
        break
      elif [[ ${ui_https} == 0 ]]; then
        ui_http_config
        break
      else
        echo_content red "Cannot enter other characters except 1 and 2"
      fi
    done

    ui_pull_or_local &&
      docker run -d --name trojan-panel-ui --restart always \
        --network=host \
        -v "${UI_NGINX_CONFIG}":"/etc/nginx/conf.d/default.conf" \
        -v ${CERT_PATH}:${CERT_PATH} \
        ${TP_IMAGE_REPO}/trojan-panel-ui:${TP_UI_IMAGE_TAG}

    if [[ -n $(docker ps -q -f "name=^trojan-panel-ui$" -f "status=running") ]]; then
      echo_content skyBlue "---> Trojan Panel Frontend installation completed"

      https_flag=$([[ -z ${ui_https} || ${ui_https} == 1 ]] && echo "https" || echo "http")
      domain_or_ip=$([[ -z ${domain} || "${domain}" == "custom_cert" ]] && echo "ip" || echo "${domain}")

      echo_content red "\n=============================================================="
      echo_content skyBlue "Trojan Panel Frontend installed successfully"
      echo_content yellow "Web management panel address: ${https_flag}://${domain_or_ip}:${trojan_panel_ui_port}"
      echo_content red "\n=============================================================="
    else
      echo_content red "---> Trojan Panel Frontend installation fails or runs abnormally, please try to repair or uninstall and reinstall"
      exit 0
    fi
  else
    echo_content skyBlue "---> You have installed the Trojan Panel Frontend"
  fi
}

# 升级已有面板的 nginx，补上 /backup、/backup-pull（老装法里没有）
ui_ensure_backup_proxy() {
  [[ -f "${UI_NGINX_CONFIG}" ]] || return 0
  grep -q "location /backup/" "${UI_NGINX_CONFIG}" && return 0
  python3 - "${UI_NGINX_CONFIG}" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
blk = """    # 定时备份 sidecar（本机 127.0.0.1:8898）
    location /backup/ {
        proxy_pass http://127.0.0.1:8898/;
        client_max_body_size 200m;
        proxy_request_buffering off;
        proxy_read_timeout 1800s;
        proxy_send_timeout 1800s;
    }

    location /backup-pull/ {
        proxy_pass http://127.0.0.1:8898/pull/;
        proxy_read_timeout 300s;
    }

"""
i = s.find("    error_page  497")
if i > 0:
    s = s[:i] + blk + s[i:]
    open(p, "w").write(s)
PY
  docker exec trojan-panel-ui nginx -s reload >/dev/null 2>&1 || true
}

# 安装/更新定时备份 sidecar（127.0.0.1:8898，nginx /backup/ 反代）
install_tp_backup() {
  echo_content green "---> Install backup sidecar (定时备份 / 数据库恢复)"
  local target=/usr/local/sbin/tpbackup-api.py
  if ! curl -fsSL --max-time 30 "https://raw.githubusercontent.com/silin12/install-script/main/tpbackup-api.py" -o "${target}.new"; then
    echo_content red "---> Download tpbackup-api.py failed, please retry later"
    return 1
  fi
  if ! python3 -m py_compile "${target}.new"; then
    echo_content red "---> tpbackup-api.py syntax check failed, aborted"
    rm -f "${target}.new"
    return 1
  fi
  install -m 755 "${target}.new" "${target}"
  rm -f "${target}.new"
  mkdir -p /tpdata/backup/daily

  cat >/etc/systemd/system/tpbackup-api.service <<'EOF'
[Unit]
Description=Trojan Panel backup sidecar (127.0.0.1:8898)
After=docker.service network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/bin/python3 /usr/local/sbin/tpbackup-api.py
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

  systemctl daemon-reload
  systemctl enable tpbackup-api >/dev/null 2>&1
  systemctl restart tpbackup-api
  sleep 1
  if systemctl is-active --quiet tpbackup-api; then
    echo_content skyBlue "---> Backup sidecar running on 127.0.0.1:8898 (panel: 系统设置 → 基础设置 → 定时备份)"
    ui_ensure_backup_proxy
  else
    echo_content red "---> Backup sidecar failed to start, check: journalctl -u tpbackup-api -n 50"
    return 1
  fi
}

# Install Trojan Panel Backend
install_trojan_panel() {
  if [[ -z $(docker ps -a -q -f "name=^trojan-panel$") ]]; then
    echo_content green "---> Install Trojan Panel Backend"

    read -r -p "Please enter the service port of the Trojan Panel Backend (default: 8081): " trojan_panel_port
    [[ -z "${trojan_panel_port}" ]] && trojan_panel_port=8081

    read -r -p "Please enter the IP address of MariaDB (default: local host): " mariadb_ip
    [[ -z "${mariadb_ip}" ]] && mariadb_ip="127.0.0.1"
    read -r -p "Please enter the port of MariaDB (default: 9507): " mariadb_port
    [[ -z "${mariadb_port}" ]] && mariadb_port=9507
    read -r -p "Please enter the username of MariaDB (default: root): " mariadb_user
    [[ -z "${mariadb_user}" ]] && mariadb_user="root"
    while read -r -p "Please enter the password of MariaDB (required): " mariadb_pas; do
      if [[ -z "${mariadb_pas}" ]]; then
        echo_content red "Password can not be empty"
      else
        break
      fi
    done

    docker exec trojan-panel-mariadb mysql --default-character-set=utf8 -h"${mariadb_ip}" -P"${mariadb_port}" -u"${mariadb_user}" -p"${mariadb_pas}" -e "create database if not exists trojan_panel_db;" &>/dev/null

    read -r -p "Please enter the IP address of Redis (default: local host): " redis_host
    [[ -z "${redis_host}" ]] && redis_host="127.0.0.1"
    read -r -p "Please enter the port of Redis (default: 6378): " redis_port
    [[ -z "${redis_port}" ]] && redis_port=6378
    while read -r -p "Please enter the Redis password (required): " redis_pass; do
      if [[ -z "${redis_pass}" ]]; then
        echo_content red "Password can not be empty"
      else
        break
      fi
    done

    docker exec trojan-panel-redis redis-cli -h "${redis_host}" -p "${redis_port}" -a "${redis_pass}" -e "flushall" &>/dev/null

    docker pull ${TP_IMAGE_REPO}/trojan-panel:${TP_IMAGE_TAG} &&
      docker run -d --name trojan-panel --restart always \
        --network=host \
        -v ${WEB_PATH}:${TROJAN_PANEL_WEBFILE} \
        -v ${TROJAN_PANEL_LOGS}:${TROJAN_PANEL_LOGS} \
        -v ${TROJAN_PANEL_CONFIG}:${TROJAN_PANEL_CONFIG} \
        -v /etc/localtime:/etc/localtime \
        -e GIN_MODE=release \
        -e "mariadb_ip=${mariadb_ip}" \
        -e "mariadb_port=${mariadb_port}" \
        -e "mariadb_user=${mariadb_user}" \
        -e "mariadb_pas=${mariadb_pas}" \
        -e "redis_host=${redis_host}" \
        -e "redis_port=${redis_port}" \
        -e "redis_pass=${redis_pass}" \
        -e "server_port=${trojan_panel_port}" \
        ${TP_IMAGE_REPO}/trojan-panel:${TP_IMAGE_TAG}

    if [[ -n $(docker ps -q -f "name=^trojan-panel$" -f "status=running") ]]; then
      echo_content skyBlue "---> Trojan Panel Backend installation completed"

      echo_content red "\n=============================================================="
      echo_content skyBlue "Trojan Panel Backend installed successfully"
      echo_content yellow "MariaDB ${mariadb_user} password (please keep it safe): ${mariadb_pas}"
      echo_content yellow "Redis password (please keep it safe): ${redis_pass}"
      echo_content yellow "System administrator Default username: sysadmin Default password: 123456"
      echo_content yellow "Please log in to the management panel to change the password in time"
      echo_content red "\n=============================================================="
    else
      echo_content red "---> Trojan Panel Backend installation fails or runs abnormally, please try to repair or uninstall and reinstall"
      exit 0
    fi
  else
    echo_content skyBlue "---> You have installed the Trojan Panel Backend"
  fi
}

# Install Trojan Panel Core
install_trojan_panel_core() {
  if [[ -z $(docker ps -a -q -f "name=^trojan-panel-core$") ]]; then
    echo_content green "---> Install Trojan Panel Core"

    read -r -p "Please enter the service port of the Trojan Panel Core (default: 8082): " trojan_panel_core_port
    [[ -z "${trojan_panel_core_port}" ]] && trojan_panel_core_port=8082

    read -r -p "Please enter the IP address of MariaDB (default: local host): " mariadb_ip
    [[ -z "${mariadb_ip}" ]] && mariadb_ip="127.0.0.1"
    read -r -p "Please enter the port of MariaDB (default: 9507): " mariadb_port
    [[ -z "${mariadb_port}" ]] && mariadb_port=9507
    read -r -p "Please enter the username of MariaDB (default: root): " mariadb_user
    [[ -z "${mariadb_user}" ]] && mariadb_user="root"
    while read -r -p "Please enter the password of MariaDB (required): " mariadb_pas; do
      if [[ -z "${mariadb_pas}" ]]; then
        echo_content red "Password can not be empty"
      else
        break
      fi
    done
    read -r -p "Please enter the database name (default: trojan_panel_db): " database
    [[ -z "${database}" ]] && database="trojan_panel_db"
    read -r -p "Please enter the user table name of the database (default: account): " account_table
    [[ -z "${account_table}" ]] && account_table="account"

    read -r -p "Please enter the IP address of Redis (default: local host): " redis_host
    [[ -z "${redis_host}" ]] && redis_host="127.0.0.1"
    read -r -p "Please enter the port of Redis (default: 6378): " redis_port
    [[ -z "${redis_port}" ]] && redis_port=6378
    while read -r -p "Please enter the Redis password (required): " redis_pass; do
      if [[ -z "${redis_pass}" ]]; then
        echo_content red "Password can not be empty"
      else
        break
      fi
    done
    read -r -p "Please enter the API port (default: 8100): " grpc_port
    [[ -z "${grpc_port}" ]] && grpc_port=8100

    domain=$(cat "${DOMAIN_FILE}")

    docker pull ${TP_IMAGE_REPO}/trojan-panel-core:${TP_IMAGE_TAG} &&
      docker run -d --name trojan-panel-core --restart always \
        --network=host \
        -v ${TROJAN_PANEL_CORE_DATA}bin/xray/config/:${TROJAN_PANEL_CORE_DATA}bin/xray/config/ \
        -v ${TROJAN_PANEL_CORE_DATA}bin/trojango/config/:${TROJAN_PANEL_CORE_DATA}bin/trojango/config/ \
        -v ${TROJAN_PANEL_CORE_DATA}bin/hysteria/config/:${TROJAN_PANEL_CORE_DATA}bin/hysteria/config/ \
        -v ${TROJAN_PANEL_CORE_DATA}bin/naiveproxy/config/:${TROJAN_PANEL_CORE_DATA}bin/naiveproxy/config/ \
        -v ${TROJAN_PANEL_CORE_DATA}bin/hysteria2/config/:${TROJAN_PANEL_CORE_DATA}bin/hysteria2/config/ \
        -v ${TROJAN_PANEL_CORE_LOGS}:${TROJAN_PANEL_CORE_LOGS} \
        -v ${TROJAN_PANEL_CORE_CONFIG}:${TROJAN_PANEL_CORE_CONFIG} \
        -v ${CERT_PATH}:${CERT_PATH} \
        -v ${WEB_PATH}:${WEB_PATH} \
        -v /etc/localtime:/etc/localtime \
        -e GIN_MODE=release \
        -e "mariadb_ip=${mariadb_ip}" \
        -e "mariadb_port=${mariadb_port}" \
        -e "mariadb_user=${mariadb_user}" \
        -e "mariadb_pas=${mariadb_pas}" \
        -e "database=${database}" \
        -e "account-table=${account_table}" \
        -e "redis_host=${redis_host}" \
        -e "redis_port=${redis_port}" \
        -e "redis_pass=${redis_pass}" \
        -e "crt_path=${CERT_PATH}${domain}.crt" \
        -e "key_path=${CERT_PATH}${domain}.key" \
        -e "grpc_port=${grpc_port}" \
        -e "server_port=${trojan_panel_core_port}" \
        ${TP_IMAGE_REPO}/trojan-panel-core:${TP_IMAGE_TAG}
    if [[ -n $(docker ps -q -f "name=^trojan-panel-core$" -f "status=running") ]]; then
      echo_content skyBlue "---> Trojan Panel Core installation completed"
    else
      echo_content red "---> Trojan Panel Core installation fails or runs abnormally, please try to repair or uninstall and reinstall"
      exit 0
    fi
  else
    echo_content skyBlue "---> You have installed the Trojan Panel Core"
  fi
}

# Update Trojan Panel database structure
update_trojan_panel_database() {
  echo_content skyBlue "---> Update Trojan Panel database structure"

  version_214_215=("v2.1.4")
  if [[ "${version_214_215[*]}" =~ "${trojan_panel_current_version}" ]]; then
    docker exec trojan-panel-mariadb mysql --default-character-set=utf8 -h"${mariadb_ip}" -P"${mariadb_port}" -u"${mariadb_user}" -p"${mariadb_pas}" -Dtrojan_panel_db -e "${sql_215}" &>/dev/null &&
      trojan_panel_current_version="v2.1.5"
  fi
  version_215_230=("v2.1.5" "v2.1.6" "v2.1.7" "v2.1.8" "v2.2.0" "v2.2.1")
  if [[ "${version_215_230[*]}" =~ "${trojan_panel_current_version}" ]]; then
    docker exec trojan-panel-mariadb mysql --default-character-set=utf8 -h"${mariadb_ip}" -P"${mariadb_port}" -u"${mariadb_user}" -p"${mariadb_pas}" -Dtrojan_panel_db -e "${sql_230}" &>/dev/null &&
      trojan_panel_current_version="v2.3.0"
  fi

  echo_content skyBlue "---> Trojan Panel database structure update completed"
}

# Update Trojan Panel Core database structure
update_trojan_panel_core_database() {
  echo_content skyBlue "---> Update Trojan Panel Core database structure"

  echo_content skyBlue "---> Trojan Panel Core database structure update completed"
}

# 取容器当前实际使用的镜像全名（repo:tag），用于判断是否需要升级
container_image() {
  docker inspect -f '{{.Config.Image}}' "$1" 2>/dev/null
}

# ----------------------- version info (live) -----------------------
TP_VER_CACHE="/tpdata/.tp_ver_cache"

# 容器实际跑的镜像 tag（v1.0.4 / latest ...），容器不存在返回空
installed_tag() {
  local img
  img=$(container_image "$1")
  [[ -z "${img}" ]] && { echo ""; return 0; }
  if [[ "${img}" == *:* ]]; then
    echo "${img##*:}"
  else
    echo "latest"
  fi
}

# 本机发行版（Debian GNU/Linux 13 (trixie) 这种）
os_pretty_name() {
  if [[ -f /etc/os-release ]]; then
    ( . /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-${NAME:-unknown}}" )
  else
    uname -sr 2>/dev/null
  fi
}

# 从 GHCR 公开仓库读实际发布过的最高版本 tag（也就是 8/9/10 能拉到的版本）
# 只认本 fork 的版本系列（默认 v1.0.），避免拿到上游的 v2.x 等 tag
ghcr_latest_tag() {
  local repo="$1" owner token tag pattern
  owner="${TP_IMAGE_REPO##*/}"
  pattern="${TP_TAG_FILTER:-v1.0.}"
  token=$(curl -fsSL --max-time 10 "https://ghcr.io/token?scope=repository:${owner}/${repo}:pull&service=ghcr.io" 2>/dev/null |
    grep -o '"token":"[^"]*"' | sed 's/.*:"//;s/"$//')
  [[ -z "${token}" ]] && { echo ""; return 0; }
  tag=$(curl -fsSL --max-time 10 -H "Authorization: Bearer ${token}" "https://ghcr.io/v2/${owner}/${repo}/tags/list" 2>/dev/null |
    tr ',' '\n' | grep -oE '"v[0-9][^"]*"' | tr -d '"' | awk -v p="${pattern}" 'index($0,p)==1' | sort -V | tail -1)
  echo "${tag}"
}

# TP_IMAGE_TAG=auto / latest 时，自动取 GHCR 上已发布的最高版本，免去手动记版本号
resolve_auto_image_tag() {
  [[ "${TP_IMAGE_TAG}" == "auto" || "${TP_IMAGE_TAG}" == "latest" ]] || return 0
  local t
  t=$(ghcr_latest_tag trojan-panel-core)
  [[ -z "${t}" ]] && t=$(ghcr_latest_tag trojan-panel)
  [[ -z "${t}" ]] && t=$(ghcr_latest_tag trojan-panel-ui)
  if [[ -z "${t}" ]]; then
    echo_content red "无法从 GHCR 读取最新版本，已回退到默认标签 v1.0.5"
    t="v1.0.5"
  fi
  TP_IMAGE_TAG="${t}"
  export TP_IMAGE_TAG
  echo_content skyBlue "已自动选择镜像版本：${TP_IMAGE_REPO} / ${TP_IMAGE_TAG}"
}

resolve_auto_image_tag

# 远端最新版本，1 小时缓存，离线时回落到 TP_IMAGE_TAG
refresh_latest_versions() {
  local now c_ui c_panel c_core c_ts
  now=$(date +%s)
  if [[ -f "${TP_VER_CACHE}" ]]; then
    IFS='|' read -r c_ui c_panel c_core c_ts <"${TP_VER_CACHE}" 2>/dev/null
  fi
  if [[ -n "${c_ts}" && "${c_ts}" =~ ^[0-9]+$ ]] && ((now - c_ts < 3600)); then
    trojan_panel_ui_latest_version="${c_ui:-${TP_IMAGE_TAG}}"
    trojan_panel_latest_version="${c_panel:-${TP_IMAGE_TAG}}"
    trojan_panel_core_latest_version="${c_core:-${TP_IMAGE_TAG}}"
    return 0
  fi

  trojan_panel_ui_latest_version=$(ghcr_latest_tag trojan-panel-ui)
  trojan_panel_latest_version=$(ghcr_latest_tag trojan-panel)
  trojan_panel_core_latest_version=$(ghcr_latest_tag trojan-panel-core)
  [[ -z "${trojan_panel_ui_latest_version}" ]] && trojan_panel_ui_latest_version="${TP_IMAGE_TAG}"
  [[ -z "${trojan_panel_latest_version}" ]] && trojan_panel_latest_version="${TP_IMAGE_TAG}"
  [[ -z "${trojan_panel_core_latest_version}" ]] && trojan_panel_core_latest_version="${TP_IMAGE_TAG}"
  mkdir -p "$(dirname "${TP_VER_CACHE}")" 2>/dev/null
  printf '%s|%s|%s|%s\n' "${trojan_panel_ui_latest_version}" "${trojan_panel_latest_version}" \
    "${trojan_panel_core_latest_version}" "${now}" >"${TP_VER_CACHE}" 2>/dev/null
}

# Update Trojan Panel Frontend
update_trojan_panel_ui() {
  if [[ -z $(docker ps -a -q -f "name=^trojan-panel-ui$") ]]; then
    echo_content red "---> Please install the Trojan Panel Frontend first"
    exit 0
  fi

  trojan_panel_ui_current_version=$(docker exec trojan-panel-ui cat ${TROJAN_PANEL_UI_DATA}version)
  if [[ -z "${trojan_panel_ui_current_version}" || ! "${trojan_panel_ui_current_version}" =~ ^v.* ]]; then
    echo_content red "---> The current version does not support online updates"
    exit 0
  fi

  echo_content yellow "Tip: The current version of the Trojan Panel Frontend (trojan-panel-ui) is ${trojan_panel_ui_current_version} the latest version is ${trojan_panel_ui_latest_version}"

  running_image=$(container_image trojan-panel-ui)
  target_image="${TP_IMAGE_REPO}/trojan-panel-ui:${TP_UI_IMAGE_TAG}"
  if [[ "${running_image}" != "${target_image}" ]]; then
    echo_content green "---> Update Trojan Panel Frontend"

    ui_pull_or_local &&
      docker rm -f trojan-panel-ui &&
      docker run -d --name trojan-panel-ui --restart always \
        --network=host \
        -v "${UI_NGINX_CONFIG}":"/etc/nginx/conf.d/default.conf" \
        -v ${CERT_PATH}:${CERT_PATH} \
        ${TP_IMAGE_REPO}/trojan-panel-ui:${TP_UI_IMAGE_TAG}

    if [[ -n $(docker ps -q -f "name=^trojan-panel-ui$" -f "status=running") ]]; then
      echo_content skyBlue "---> Trojan Panel Frontend update completed"
    else
      echo_content red "---> Trojan Panel Frontend update fails or runs abnormally, please try to repair or uninstall and reinstall"
    fi
  else
    echo_content skyBlue "---> You have installed the latest version of the Trojan Panel Frontend"
  fi
}

# Update Trojan Panel Backend
update_trojan_panel() {
  if [[ -z $(docker ps -a -q -f "name=^trojan-panel$") ]]; then
    echo_content red "---> Please install the Trojan Panel Backend first"
    exit 0
  fi

  trojan_panel_current_version=$(docker exec trojan-panel ./trojan-panel -version)
  if [[ -z "${trojan_panel_current_version}" || ! "${trojan_panel_current_version}" =~ ^v.* || ! $(version_ge "${trojan_panel_current_version}" "v2.1.4") ]]; then
    echo_content red "---> The current version does not support online updates"
    exit 0
  fi

  echo_content yellow "Tip: The current version of the Trojan Panel Backend (trojan-panel) is ${trojan_panel_current_version} The latest version is ${trojan_panel_latest_version}"

  running_image=$(container_image trojan-panel)
  target_image="${TP_IMAGE_REPO}/trojan-panel:${TP_IMAGE_TAG}"
  if [[ "${running_image}" != "${target_image}" ]]; then
    echo_content green "---> Update Trojan Panel Backend"

    mariadb_ip=$(get_ini_value ${trojan_panel_config_path} mysql.host)
    mariadb_port=$(get_ini_value ${trojan_panel_config_path} mysql.port)
    mariadb_user=$(get_ini_value ${trojan_panel_config_path} mysql.user)
    mariadb_pas=$(get_ini_value ${trojan_panel_config_path} mysql.password)
    redis_host=$(get_ini_value ${trojan_panel_config_path} redis.host)
    redis_port=$(get_ini_value ${trojan_panel_config_path} redis.port)
    redis_pass=$(get_ini_value ${trojan_panel_config_path} redis.password)
    trojan_panel_port=$(get_ini_value ${trojan_panel_config_path} server.port)

    update_trojan_panel_database

    docker exec trojan-panel-redis redis-cli -h "${redis_host}" -p "${redis_port}" -a "${redis_pass}" -e "flushall" &>/dev/null

    docker rm -f trojan-panel &&
      docker rmi -f ${TP_IMAGE_REPO}/trojan-panel:${TP_IMAGE_TAG}

    docker pull ${TP_IMAGE_REPO}/trojan-panel:${TP_IMAGE_TAG} &&
      docker run -d --name trojan-panel --restart always \
        --network=host \
        -v ${WEB_PATH}:${TROJAN_PANEL_WEBFILE} \
        -v ${TROJAN_PANEL_LOGS}:${TROJAN_PANEL_LOGS} \
        -v ${TROJAN_PANEL_CONFIG}:${TROJAN_PANEL_CONFIG} \
        -v /etc/localtime:/etc/localtime \
        -e GIN_MODE=release \
        -e "mariadb_ip=${mariadb_ip}" \
        -e "mariadb_port=${mariadb_port}" \
        -e "mariadb_user=${mariadb_user}" \
        -e "mariadb_pas=${mariadb_pas}" \
        -e "redis_host=${redis_host}" \
        -e "redis_port=${redis_port}" \
        -e "redis_pass=${redis_pass}" \
        -e "server_port=${trojan_panel_port}" \
        ${TP_IMAGE_REPO}/trojan-panel:${TP_IMAGE_TAG}

    if [[ -n $(docker ps -q -f "name=^trojan-panel$" -f "status=running") ]]; then
      echo_content skyBlue "---> Trojan Panel backend update completed"
    else
      echo_content red "---> Trojan Panel Backend update fails or runs abnormally, please try to repair or uninstall and reinstall"
    fi
  else
    echo_content skyBlue "---> You have installed the latest version of the Trojan Panel Backend"
  fi
}

# Update Trojan Panel Core
update_trojan_panel_core() {
  if [[ -z $(docker ps -a -q -f "name=^trojan-panel-core$") ]]; then
    echo_content red "---> Please install the Trojan Panel Core first"
    exit 0
  fi

  trojan_panel_core_current_version=$(docker exec trojan-panel-core ./trojan-panel-core -version)
  if [[ -z "${trojan_panel_core_current_version}" || ! "${trojan_panel_core_current_version}" =~ ^v.* || ! $(version_ge "${trojan_panel_core_current_version}" "v2.1.1") ]]; then
    echo_content red "---> The current version does not support online updates"
    exit 0
  fi

  echo_content yellow "Tip: The current version of the Trojan Panel Core (trojan-panel-core) is ${trojan_panel_core_current_version} The latest version is ${trojan_panel_core_latest_version}"

  running_image=$(container_image trojan-panel-core)
  target_image="${TP_IMAGE_REPO}/trojan-panel-core:${TP_IMAGE_TAG}"
  if [[ "${running_image}" != "${target_image}" ]]; then
    echo_content green "---> Update Trojan Panel Core"

    mariadb_ip=$(get_ini_value ${trojan_panel_core_config_path} mysql.host)
    mariadb_port=$(get_ini_value ${trojan_panel_core_config_path} mysql.port)
    mariadb_user=$(get_ini_value ${trojan_panel_core_config_path} mysql.user)
    mariadb_pas=$(get_ini_value ${trojan_panel_core_config_path} mysql.password)
    redis_host=$(get_ini_value ${trojan_panel_core_config_path} redis.host)
    redis_port=$(get_ini_value ${trojan_panel_core_config_path} redis.port)
    redis_pass=$(get_ini_value ${trojan_panel_core_config_path} redis.password)
    grpc_port=$(get_ini_value ${trojan_panel_core_config_path} grpc.port)
    trojan_panel_core_port=$(get_ini_value ${trojan_panel_core_config_path} server.port)

    update_trojan_panel_core_database

    docker exec trojan-panel-redis redis-cli -h "${redis_host}" -p "${redis_port}" -a "${redis_pass}" -e "flushall" &>/dev/null

    docker rm -f trojan-panel-core &&
      docker rmi -f ${TP_IMAGE_REPO}/trojan-panel-core:${TP_IMAGE_TAG}

    domain=$(cat "${DOMAIN_FILE}")

    docker pull ${TP_IMAGE_REPO}/trojan-panel-core:${TP_IMAGE_TAG} &&
      docker run -d --name trojan-panel-core --restart always \
        --network=host \
        -v ${TROJAN_PANEL_CORE_DATA}bin/xray/config/:${TROJAN_PANEL_CORE_DATA}bin/xray/config/ \
        -v ${TROJAN_PANEL_CORE_DATA}bin/trojango/config/:${TROJAN_PANEL_CORE_DATA}bin/trojango/config/ \
        -v ${TROJAN_PANEL_CORE_DATA}bin/hysteria/config/:${TROJAN_PANEL_CORE_DATA}bin/hysteria/config/ \
        -v ${TROJAN_PANEL_CORE_DATA}bin/naiveproxy/config/:${TROJAN_PANEL_CORE_DATA}bin/naiveproxy/config/ \
        -v ${TROJAN_PANEL_CORE_DATA}bin/hysteria2/config/:${TROJAN_PANEL_CORE_DATA}bin/hysteria2/config/ \
        -v ${TROJAN_PANEL_CORE_LOGS}:${TROJAN_PANEL_CORE_LOGS} \
        -v ${TROJAN_PANEL_CORE_CONFIG}:${TROJAN_PANEL_CORE_CONFIG} \
        -v ${CERT_PATH}:${CERT_PATH} \
        -v ${WEB_PATH}:${WEB_PATH} \
        -v /etc/localtime:/etc/localtime \
        -e GIN_MODE=release \
        -e "mariadb_ip=${mariadb_ip}" \
        -e "mariadb_port=${mariadb_port}" \
        -e "mariadb_user=${mariadb_user}" \
        -e "mariadb_pas=${mariadb_pas}" \
        -e "database=${database}" \
        -e "account-table=${account_table}" \
        -e "redis_host=${redis_host}" \
        -e "redis_port=${redis_port}" \
        -e "redis_pass=${redis_pass}" \
        -e "crt_path=${CERT_PATH}${domain}.crt" \
        -e "key_path=${CERT_PATH}${domain}.key" \
        -e "grpc_port=${grpc_port}" \
        -e "server_port=${trojan_panel_core_port}" \
        ${TP_IMAGE_REPO}/trojan-panel-core:${TP_IMAGE_TAG}

    if [[ -n $(docker ps -q -f "name=^trojan-panel-core$" -f "status=running") ]]; then
      echo_content skyBlue "---> Trojan Panel Core update completed"
    else
      echo_content red "---> Trojan Panel Core update fails or runs abnormally, please try to repair or uninstall and reinstall"
    fi
  else
    echo_content skyBlue "---> You have installed the latest version of the Trojan Panel Core"
  fi
}

# Uninstall Caddy2+https
uninstall_caddy2() {
  if [[ -n $(docker ps -a -q -f "name=^trojan-panel-caddy$") ]]; then
    echo_content green "---> Uninstall Caddy2+https"

    docker rm -f trojan-panel-caddy &&
      rm -rf ${CADDY_DATA}

    echo_content skyBlue "---> Caddy2+https uninstallation completed"
  else
    echo_content red "---> Please install Caddy2+https first"
  fi
}

# Uninstall Nginx
uninstall_nginx() {
  if [[ -n $(docker ps -a -q -f "name=^trojan-panel-nginx") ]]; then
    echo_content green "---> Uninstall Nginx"

    docker rm -f trojan-panel-nginx &&
      rm -rf ${NGINX_DATA}

    echo_content skyBlue "---> Nginx uninstallation completed"
  else
    echo_content red "---> Please install Nginx first"
  fi
}

# Uninstall MariaDB
uninstall_mariadb() {
  if [[ -n $(docker ps -a -q -f "name=^trojan-panel-mariadb$") ]]; then
    echo_content green "---> Uninstall MariaDB"

    docker rm -f trojan-panel-mariadb &&
      rm -rf ${MARIA_DATA}

    echo_content skyBlue "---> MariaDB uninstall completed"
  else
    echo_content red "---> Please install MariaDB first"
  fi
}

# Uninstall Redis
uninstall_redis() {
  if [[ -n $(docker ps -a -q -f "name=^trojan-panel-redis$") ]]; then
    echo_content green "---> Uninstall Redis"

    docker rm -f trojan-panel-redis &&
      rm -rf ${REDIS_DATA}

    echo_content skyBlue "---> Redis uninstall completed"
  else
    echo_content red "---> Please install Redis first"
  fi
}

# Uninstall Trojan Panel Frontend
uninstall_trojan_panel_ui() {
  if [[ -n $(docker ps -a -q -f "name=^trojan-panel-ui$") ]]; then
    echo_content green "---> Uninstall Trojan Panel Frontend"

    docker rm -f trojan-panel-ui &&
      docker rmi -f ${TP_IMAGE_REPO}/trojan-panel-ui:${TP_UI_IMAGE_TAG} &&
      rm -rf ${TROJAN_PANEL_UI_DATA}

    echo_content skyBlue "---> Trojan Panel Frontend uninstallation completed"
  else
    echo_content red "---> Please install the Trojan Panel Frontend first"
  fi
}

# Uninstall Trojan Panel Backend
uninstall_trojan_panel() {
  if [[ -n $(docker ps -a -q -f "name=^trojan-panel$") ]]; then
    echo_content green "---> Uninstall Trojan Panel Backend"

    docker rm -f trojan-panel &&
      docker rmi -f ${TP_IMAGE_REPO}/trojan-panel:${TP_IMAGE_TAG} &&
      rm -rf ${TROJAN_PANEL_DATA}

    echo_content skyBlue "---> Trojan Panel Backend uninstallation completed"
  else
    echo_content red "---> Please install the Trojan Panel Backend first"
  fi
}

# Uninstall Trojan Panel Core
uninstall_trojan_panel_core() {
  if [[ -n $(docker ps -a -q -f "name=^trojan-panel-core$") ]]; then
    echo_content green "---> Uninstall Trojan Panel Core"

    docker rm -f trojan-panel-core &&
      docker rmi -f ${TP_IMAGE_REPO}/trojan-panel-core:${TP_IMAGE_TAG} &&
      rm -rf ${TROJAN_PANEL_CORE_DATA}

    echo_content skyBlue "---> Trojan Panel Core uninstallation completed"
  else
    echo_content red "---> Please install the Trojan Panel Core first"
  fi
}

# Uninstall all Trojan Panel related containers
uninstall_all() {
  echo_content green "---> Uninstall all Trojan Panel related containers"

  docker rm -f $(docker ps -a -q -f "name=^trojan-panel")
  docker rmi -f $(docker images | grep "^${TP_IMAGE_REPO}/trojan-panel" | awk '{print $3}')
  rm -rf ${TP_DATA}

  echo_content skyBlue "---> Uninstall all Trojan Panel related containers completed"
}

# Modify Trojan Panel Frontend port
update_trojan_panel_ui_port() {
  if [[ -n $(docker ps -q -f "name=^trojan-panel-ui$" -f "status=running") ]]; then
    echo_content green "---> Modify Trojan Panel Frontend port"

    trojan_panel_ui_port=$(grep 'listen.*ssl' ${UI_NGINX_CONFIG} | awk '{print $2}')
    if [[ -z "${trojan_panel_ui_port}" ]]; then
      ui_https=0
      trojan_panel_ui_port=$(grep -oP 'listen\s+\K\d+' ${UI_NGINX_CONFIG} | awk 'NR==1')
    fi
    if [[ -z "${trojan_panel_ui_port}" ]]; then
      echo_content red "---> Trojan Panel Frontend port not queried"
      exit 0
    fi
    echo_content yellow "Tip: The current port of the Trojan Panel Frontend (trojan-panel-ui) is ${trojan_panel_ui_port}"

    read -r -p "Please enter the new port of the Trojan Panel Frontend (default: 8888): " trojan_panel_ui_port
    [[ -z "${trojan_panel_ui_port}" ]] && trojan_panel_ui_port="8888"

    if [[ ${ui_https} == 0 ]]; then
      # http
      sed -i "s/listen.*;/listen       ${trojan_panel_ui_port};/g" ${UI_NGINX_CONFIG} &&
        sed -i "s/http:\/\/\$host:.*\$request_uri;/http:\/\/\$host:${trojan_panel_ui_port}\$request_uri;/g" ${UI_NGINX_CONFIG} &&
        docker restart trojan-panel-ui
    else
      # https
      sed -i "s/listen.*ssl;/listen       ${trojan_panel_ui_port} ssl;/g" ${UI_NGINX_CONFIG} &&
        sed -i "s/https:\/\/\$host:.*\$request_uri;/https:\/\/\$host:${trojan_panel_ui_port}\$request_uri;/g" ${UI_NGINX_CONFIG} &&
        docker restart trojan-panel-ui
    fi

    if [[ "$?" == "0" ]]; then
      echo_content skyBlue "---> Trojan Panel Frontend port modification completed"
    else
      echo_content red "---> Trojan Panel Frontend port modification failed"
    fi
  else
    echo_content red "---> The Trojan Panel Frontend is not installed or is running abnormally, please repair or uninstall and reinstall and try again"
  fi
}

# Refresh Redis cache
redis_flush_all() {
  if [[ -z $(docker ps -a -q -f "name=^trojan-panel-redis$") ]]; then
    echo_content red "---> Please install Redis first"
    exit 0
  fi

  if [[ -z $(docker ps -q -f "name=^trojan-panel-redis$" -f "status=running") ]]; then
    echo_content red "---> Redis is running abnormally"
    exit 0
  fi

  echo_content green "---> Refresh Redis cache"

  read -r -p "Please enter the IP address of Redis (default: local host): " redis_host
  [[ -z "${redis_host}" ]] && redis_host="127.0.0.1"
  read -r -p "Please enter the port of Redis (default: 6378): " redis_port
  [[ -z "${redis_port}" ]] && redis_port=6378
  while read -r -p "Please enter the Redis password (required): " redis_pass; do
    if [[ -z "${redis_pass}" ]]; then
      echo_content red "Password can not be empty"
    else
      break
    fi
  done

  docker exec trojan-panel-redis redis-cli -h "${redis_host}" -p "${redis_port}" -a "${redis_pass}" -e "flushall" &>/dev/null

  echo_content skyBlue "---> Redis cache refresh completed"
}

# Replace certificate
change_cert() {
  domain_1=$(cat "${DOMAIN_FILE}")

  if [[ -n $(docker ps -a -q -f "name=^trojan-panel-caddy$") ]]; then
    docker rm -f trojan-panel-caddy &&
      rm -rf ${CADDY_LOG}* &&
      echo "" >${CADDY_CONFIG} &&
      rm -rf ${WEB_PATH}*
  fi

  rm -rf ${CERT_PATH}* &&
    echo "" >${DOMAIN_FILE}

  install_reverse_proxy
  install_cert

  domain_2=$(cat "${DOMAIN_FILE}")
  if [[ -n "${domain_1}" && -n "${domain_2}" ]]; then
    if [[ -n $(docker ps -a -q -f "name=^trojan-panel-nginx$") ]]; then
      sed -i "s/${domain_1}/${domain_2}/g" ${NGINX_CONFIG} &&
        docker restart trojan-panel-nginx
    fi
    if [[ -n $(docker ps -a -q -f "name=^trojan-panel-ui$") ]]; then
      sed -i "s/${domain_1}/${domain_2}/g" ${UI_NGINX_DATA} &&
        docker restart trojan-panel-ui
    fi
    if [[ -n $(docker ps -a -q -f "name=^trojan-panel-core$") ]]; then
      find /tpdata/trojan-panel-core/bin/ -type f -exec sed -i "s/${domain_1}/${domain_2}/g" {} + &&
        sed -i "s/${domain_1}/${domain_2}/g" ${trojan_panel_core_config_path} &&
        docker restart trojan-panel-core
    fi
  fi
}

# Forgot sysadmin password
forget_pass() {
  while :; do
    echo_content yellow "1. Query MariaDB password"
    echo_content yellow "2. Query Redis password"
    echo_content yellow "3. Reset the username and password of the admin panel system administrator"
    echo_content yellow "4. Quit"
    read -r -p "Please choose (default: 4): " forget_pass_option
    [[ -z "${forget_pass_option}" ]] && forget_pass_option=4
    case ${forget_pass_option} in
    1)
      if [[ -n $(docker ps -a -q -f "name=^trojan-panel$") ]]; then
        mariadb_user=$(get_ini_value ${trojan_panel_config_path} mysql.user)
        mariadb_pas=$(get_ini_value ${trojan_panel_config_path} mysql.password)
        echo_content red "\n=============================================================="
        echo_content yellow "MariaDB ${mariadb_user} password (please keep it safe): ${mariadb_pas}"
        echo_content red "\n=============================================================="
      else
        echo_content red "---> Please execute on the Trojan Panel backend server"
      fi
      ;;
    2)
      if [[ -n $(docker ps -a -q -f "name=^trojan-panel$") ]]; then
        redis_pass=$(get_ini_value ${trojan_panel_config_path} redis.password)
        echo_content red "\n=============================================================="
        echo_content yellow "Redis password (please keep it safe): ${redis_pass}"
        echo_content red "\n=============================================================="
      else
        echo_content red "---> Please execute on the Trojan Panel backend server"
      fi
      ;;
    3)
      if [[ -n $(docker ps -a -q -f "name=^trojan-panel-mariadb$") ]]; then
        read -r -p "Please enter the IP address of MariaDB (default: local host): " mariadb_ip
        [[ -z "${mariadb_ip}" ]] && mariadb_ip="127.0.0.1"
        read -r -p "Please enter the port of MariaDB (default: 9507): " mariadb_port
        [[ -z "${mariadb_port}" ]] && mariadb_port=9507
        read -r -p "Please enter the username of MariaDB (default: root): " mariadb_user
        [[ -z "${mariadb_user}" ]] && mariadb_user="root"
        while read -r -p "Please enter the password of MariaDB (required): " mariadb_pas; do
          if [[ -z "${mariadb_pas}" ]]; then
            echo_content red "Password can not be empty"
          else
            break
          fi
        done

        docker exec trojan-panel-mariadb mysql --default-character-set=utf8 -h"${mariadb_ip}" -P"${mariadb_port}" -u"${mariadb_user}" -p"${mariadb_pas}" -Dtrojan_panel_db -e "update account set username = 'sysadmin',pass = 'tFjD2X1F6i9FfWp2GDU5Vbi1conuaChDKIYbw9zMFrqvMoSz',hash='4366294571b8b267d9cf15b56660f0a70659568a86fc270a52fdc9e5',deleted = 0 where id = 1 limit 1"
        if [[ "$?" == "0" ]]; then
          echo_content red "\n=============================================================="
          echo_content yellow "System administrator Default username: sysadmin Default password: 123456"
          echo_content yellow "Please log in to the management panel to change the password in time"
          echo_content red "\n=============================================================="
        else
          echo_content red "Admin panel sysadmin username and password reset failed"
        fi
      else
        echo_content red "---> Please execute on the MariaDB server"
      fi
      ;;
    4)
      break
      ;;
    *)
      echo_content red "No such option"
      continue
      ;;
    esac
  done
}

# Fault detection
failure_testing() {
  echo_content green "---> Start troubleshooting"
  if [[ ! $(docker -v 2>/dev/null) ]]; then
    echo_content red "---> Docker is running abnormally"
  else
    if [[ -n $(docker ps -a -q -f "name=^trojan-panel-caddy$") ]]; then
      if [[ -z $(docker ps -q -f "name=^trojan-panel-caddy$" -f "status=running") ]]; then
        echo_content red "---> Caddy2 is running abnormally and the running log is as follows:"
        docker logs trojan-panel-caddy
      fi
      domain=$(cat "${DOMAIN_FILE}")
      if [[ -n ${domain} && ! -f "${CERT_PATH}${domain}.crt" ]]; then
        echo_content red "---> The certificate application is abnormal, please try 1. Change the sub-domain name to re-build 2. Restart the server to re-apply for the certificate 3. Re-build and select the custom certificate option"
        if [[ -f ${CADDY_LOG}error.log ]]; then
          echo_content red "Caddy2 error log is as follows:"
          tail -n 20 ${CADDY_LOG}error.log | grep error
        fi
      fi
    fi
    if [[ -n $(docker ps -a -q -f "name=^trojan-panel-mariadb$") && -z $(docker ps -q -f "name=^trojan-panel-mariadb$" -f "status=running") ]]; then
      echo_content red "---> The MariaDB is running abnormally and the running log is as follows:"
      docker logs trojan-panel-mariadb
    fi
    if [[ -n $(docker ps -a -q -f "name=^trojan-panel-redis$") && -z $(docker ps -q -f "name=^trojan-panel-redis$" -f "status=running") ]]; then
      echo_content red "---> The Redis is running abnormally and the running log is as follows:"
      docker logs trojan-panel-redis
    fi
    if [[ -n $(docker ps -a -q -f "name=^trojan-panel$") && -z $(docker ps -q -f "name=^trojan-panel$" -f "status=running") ]]; then
      echo_content red "---> The Trojan Panel Backend is running abnormally and the running log is as follows:"
      if [[ -f ${TROJAN_PANEL_LOGS}trojan-panel.log ]]; then
        tail -n 20 ${TROJAN_PANEL_LOGS}trojan-panel.log | grep error
      else
        docker logs trojan-panel
      fi
    fi
    if [[ -n $(docker ps -a -q -f "name=^trojan-panel-ui$") && -z $(docker ps -q -f "name=^trojan-panel-ui$" -f "status=running") ]]; then
      echo_content red "---> The Trojan Panel Frontend is running abnormally and the running log is as follows:"
      docker logs trojan-panel-ui
    fi
    if [[ -n $(docker ps -a -q -f "name=^trojan-panel-core$") && -z $(docker ps -q -f "name=^trojan-panel-core$" -f "status=running") ]]; then
      echo_content red "---> The Trojan Panel Core is running abnormally and the running log is as follows:"
      if [[ -f ${TROJAN_PANEL_CORE_LOGS}trojan-panel.log ]]; then
        tail -n 20 ${TROJAN_PANEL_CORE_LOGS}trojan-panel.log | grep error
      else
        docker logs trojan-panel-core
      fi
    fi
  fi
  echo_content green "---> Troubleshooting ended"
}

log_query() {
  while :; do
    echo_content skyBlue "Applications that can query logs are as follows:"
    echo_content yellow "1. Trojan Panel Backend"
    echo_content yellow "2. Trojan Panel Frontend"
    echo_content yellow "3. Quit"
    read -r -p "Please select an application (default: 3): " select_log_query_type
    [[ -z "${select_log_query_type}" ]] && select_log_query_type=3

    case ${select_log_query_type} in
    1)
      log_file_path=${TROJAN_PANEL_LOGS}trojan-panel.log
      ;;
    2)
      log_file_path=${TROJAN_PANEL_CORE_LOGS}trojan-panel-core.log
      ;;
    3)
      break
      ;;
    *)
      echo_content red "No such option"
      continue
      ;;
    esac

    read -r -p "Please enter the number of rows to query (default: 20): " select_log_query_line_type
    [[ -z "${select_log_query_line_type}" ]] && select_log_query_line_type=20

    if [[ -f ${log_file_path} ]]; then
      echo_content skyBlue "The log is as follows:"
      tail -n ${select_log_query_line_type} ${log_file_path}
    else
      echo_content red "No log file exists"
    fi
  done
}

version_query() {
  refresh_latest_versions
  local ui_tag panel_tag core_tag
  echo_content skyBlue "Install script: v${SCRIPT_VERSION}    images: panel/core ${TP_IMAGE_TAG}, ui ${TP_UI_IMAGE_TAG}"
  echo_content skyBlue "Memory: $(free -m | awk '/^Mem:/{print $2"MB total, "$7"MB available"}')    Swap: $(free -m | awk '/^Swap:/{print $2"MB total, "$3"MB used"}')    swappiness=$(cat /proc/sys/vm/swappiness 2>/dev/null)"

  ui_tag=$(installed_tag trojan-panel-ui)
  if [[ -z "${ui_tag}" ]]; then
    echo_content yellow "Trojan Panel Frontend(trojan-panel-ui): not installed, latest is ${trojan_panel_ui_latest_version}"
  elif [[ "${ui_tag}" == "${trojan_panel_ui_latest_version}" ]]; then
    echo_content skyBlue "Trojan Panel Frontend(trojan-panel-ui): ${ui_tag}, latest is ${trojan_panel_ui_latest_version} (up to date)"
  else
    echo_content yellow "Trojan Panel Frontend(trojan-panel-ui): ${ui_tag}, latest is ${trojan_panel_ui_latest_version} (press 8 to update)"
  fi

  panel_tag=$(installed_tag trojan-panel)
  if [[ -z "${panel_tag}" ]]; then
    echo_content yellow "Trojan Panel Backend(trojan-panel): not installed, latest is ${trojan_panel_latest_version}"
  elif [[ "${panel_tag}" == "${trojan_panel_latest_version}" ]]; then
    echo_content skyBlue "Trojan Panel Backend(trojan-panel): ${panel_tag}, latest is ${trojan_panel_latest_version} (up to date)"
  else
    echo_content yellow "Trojan Panel Backend(trojan-panel): ${panel_tag}, latest is ${trojan_panel_latest_version} (press 9 to update)"
  fi

  core_tag=$(installed_tag trojan-panel-core)
  if [[ -z "${core_tag}" ]]; then
    echo_content yellow "Trojan Panel Core(trojan-panel-core): not installed, latest is ${trojan_panel_core_latest_version}"
  elif [[ "${core_tag}" == "${trojan_panel_core_latest_version}" ]]; then
    echo_content skyBlue "Trojan Panel Core(trojan-panel-core): ${core_tag}, latest is ${trojan_panel_core_latest_version} (up to date)"
  else
    echo_content yellow "Trojan Panel Core(trojan-panel-core): ${core_tag}, latest is ${trojan_panel_core_latest_version} (press 10 to update)"
  fi

  if [[ "${trojan_panel_ui_latest_version}" != "${TP_IMAGE_TAG}" ||
    "${trojan_panel_latest_version}" != "${TP_IMAGE_TAG}" ||
    "${trojan_panel_core_latest_version}" != "${TP_IMAGE_TAG}" ]]; then
    echo_content yellow "Note: this script deploys tag ${TP_IMAGE_TAG} by default. To deploy a newer tag: TP_IMAGE_TAG=<tag> bash <(curl -fsSL https://raw.githubusercontent.com/silin12/install-script/main/install_script.sh)"
  fi
}

# ----------------------- auto register this machine -----------------------
# 取本机公网 IP，拿不到就返回空串，调用处兜底 127.0.0.1
get_panel_server_ip() {
  local ip=""
  for api in "https://api.ipify.org" "https://ifconfig.me/ip" "https://ipinfo.io/ip"; do
    ip=$(curl -fsSL --max-time 5 "${api}" 2>/dev/null | tr -d '\r\n ')
    if [[ "${ip}" =~ ^[0-9]{1,3}\.([0-9]{1,3}\.){2}[0-9]{1,3}$ ]]; then
      echo "${ip}"
      return 0
    fi
  done
  echo ""
}

# 把面板机自己写进 node_server 表，让「服务器列表」默认就有这条记录，重复执行不会插重复
register_panel_server() {
  if [[ -z $(docker ps -q -f "name=^trojan-panel-mariadb$" -f "status=running") ]]; then
    echo_content yellow "---> MariaDB is not running, skip registering this machine into the server list"
    return 0
  fi

  local db_user="${mariadb_user}"
  local db_pas="${mariadb_pas}"
  local db_port="${mariadb_port}"
  local db_name="${database}"
  local db_host="${mariadb_ip}"
  local grpc="${grpc_port}"

  # 文件不存在就别去读，避免装 2 时 core 的 config.ini 还没生成而刷出一行报错
  ini_get() {
    [[ -f "$1" ]] || return 0
    get_ini_value "$1" "$2"
  }

  [[ -z "${db_pas}" ]] && db_pas=$(ini_get "${trojan_panel_core_config_path}" mysql.password)
  [[ -z "${db_pas}" ]] && db_pas=$(ini_get "${trojan_panel_config_path}" mysql.password)
  [[ -z "${db_user}" ]] && db_user=$(ini_get "${trojan_panel_core_config_path}" mysql.user)
  [[ -z "${db_user}" ]] && db_user="root"
  [[ -z "${db_port}" ]] && db_port=$(ini_get "${trojan_panel_core_config_path}" mysql.port)
  [[ -z "${db_port}" ]] && db_port="9507"
  [[ -z "${db_name}" ]] && db_name=$(ini_get "${trojan_panel_core_config_path}" mysql.database)
  [[ -z "${db_name}" ]] && db_name="trojan_panel_db"
  [[ -z "${db_host}" ]] && db_host="127.0.0.1"
  [[ -z "${grpc}" ]] && grpc=$(ini_get "${trojan_panel_core_config_path}" grpc.port)
  [[ -z "${grpc}" ]] && grpc="8100"

  if [[ -z "${db_pas}" ]]; then
    echo_content red "---> MariaDB password not found, skip registering this machine into the server list"
    echo_content yellow "    Please add it manually in the panel: name=面板服务器 grpc_port=${grpc}"
    return 0
  fi

  local ip=$(get_panel_server_ip)
  if [[ -z "${ip}" ]]; then
    ip="127.0.0.1"
  fi

  # 后端刚起来时还在建表（node_server 由 Go 程序启动时创建），最多等 30 秒
  local table_ready=0
  local i=0
  while [[ ${i} -lt 30 ]]; do
    if docker exec trojan-panel-mariadb mysql --default-character-set=utf8 -h"${db_host}" -P"${db_port}" -u"${db_user}" -p"${db_pas}" -D"${db_name}" \
        -N -e "show tables like 'node_server'" 2>/dev/null | grep -q node_server; then
      table_ready=1
      break
    fi
    i=$((i + 1))
    sleep 1
  done

  if [[ ${table_ready} -eq 0 ]]; then
    echo_content red "---> node_server table is not ready, skip registering this machine into the server list"
    echo_content yellow "    Please add it manually in the panel: name=面板服务器 ip=${ip} grpc_port=${grpc}"
    return 0
  fi

  local sql_err
  sql_err=$(docker exec trojan-panel-mariadb mysql --default-character-set=utf8 -h"${db_host}" -P"${db_port}" -u"${db_user}" -p"${db_pas}" -D"${db_name}" \
    -e "insert into node_server (ip,name,grpc_port) select '${ip}','面板服务器',${grpc} from dual where not exists (select 1 from node_server where name='面板服务器');" 2>&1 | grep -v "Using a password")

  local registered_ip
  registered_ip=$(docker exec trojan-panel-mariadb mysql --default-character-set=utf8 -h"${db_host}" -P"${db_port}" -u"${db_user}" -p"${db_pas}" -D"${db_name}" \
    -N -e "select ip from node_server where name='面板服务器' limit 1" 2>/dev/null)

  if [[ -n "${registered_ip}" ]]; then
    echo_content skyBlue "---> This machine is registered in the server list: name=面板服务器 ip=${registered_ip} grpc_port=${grpc}"
    echo_content yellow "    If the panel shows offline for it, edit the record and change the ip to 127.0.0.1"
  else
    echo_content red "---> Register this machine into the server list failed, please add it manually"
    echo_content yellow "    name=面板服务器 ip=${ip} grpc_port=${grpc}"
    if [[ -n "${sql_err}" ]]; then
      echo_content yellow "    SQL error: ${sql_err}"
    fi
  fi
}

# Install/Repair DB Guard: whitelist for 9507/6378 + panel "communication firewall" sidecar
install_dbguard() {
  if [[ -z $(docker ps -a -q -f "name=^trojan-panel-ui$") ]]; then
    echo_content red "---> Please install the Trojan Panel Frontend first"
    return 1
  fi

  echo_content green "---> Install DB Guard (whitelist + firewall for MariaDB/Redis ports)"
  local dbguard_script=/tmp/dbguard-install.sh
  if ! curl -fsSL --max-time 30 "https://raw.githubusercontent.com/silin12/install-script/main/dbguard-install.sh" -o ${dbguard_script}; then
    echo_content red "---> Download dbguard-install.sh failed, please run it manually later"
    return 1
  fi

  if bash ${dbguard_script}; then
    echo_content skyBlue "---> DB Guard installation completed"
  else
    echo_content red "---> DB Guard installation fails, please run: bash ${dbguard_script}"
  fi
}

# ----------------------- swap (auto on core install) -----------------------
# 小内存机器（1G 及以下）跑 core/hysteria2/xray 很容易被 OOM killer 直接杀掉，
# 表现为“面板显示在线、客户端全断、只能重装”。装 Core 时默认补一块 swap 兜底。
# 幂等：已有 swap 总量 >= TP_SWAP_SIZE 则跳过；可用 TP_SWAP_DISABLE=1 关闭。
setup_swap() {
  local want="${TP_SWAP_SIZE:-1024}" file="/swapfile"
  local cur_mb=0 avail_mb=0 need_mb=0

  if [[ "${TP_SWAP_DISABLE}" == "1" ]]; then
    echo_content skyBlue "---> Swap setup skipped (TP_SWAP_DISABLE=1)"
    return 0
  fi
  echo_content green "---> Swap setup (target: ${want}MB)"

  cur_mb=$(awk '/^SwapTotal:/{printf "%d", $2/1024}' /proc/meminfo)
  cur_mb=${cur_mb:-0}
  if [[ ${cur_mb} -ge ${want} ]]; then
    echo_content skyBlue "---> Swap already ${cur_mb}MB (>= ${want}MB), skip"
    return 0
  fi

  avail_mb=$(df -Pm / 2>/dev/null | awk 'NR==2{print $4}')
  avail_mb=${avail_mb:-0}
  if [[ ${avail_mb} -lt $(( want * 2 )) ]]; then
    echo_content red "---> Not enough disk space (${avail_mb}MB free on /, need $(( want * 2 ))MB), swap skipped"
    return 0
  fi

  if [[ -f "${file}" ]] && grep -qE "^[^[:space:]]*[[:space:]]*${file}[[:space:]]" /proc/swaps 2>/dev/null; then
    echo_content skyBlue "---> ${file} is already active"
  else
    if [[ -f "${file}" ]]; then
      echo_content yellow "---> Reuse existing ${file}"
    else
      need_mb=$(( want - cur_mb ))
      echo_content skyBlue "---> Creating ${need_mb}MB swapfile at ${file}"
      # btrfs 上必须先建 nocow 空文件再写入，直接 fallocate 出来的文件无法 swapon
      if [[ "$(stat -f -c %T / 2>/dev/null)" == "btrfs" ]]; then
        truncate -s 0 "${file}" 2>/dev/null
        chattr +C "${file}" >/dev/null 2>&1
      fi
      if ! fallocate -l "${need_mb}M" "${file}" 2>/dev/null; then
        dd if=/dev/zero of="${file}" bs=1M count="${need_mb}" status=none 2>/dev/null ||
          dd if=/dev/zero of="${file}" bs=1M count="${need_mb}" 2>/dev/null
      fi
      # 只有文件没真正写入数据（大小不符）时才放弃，避免把小文件当 swap 用
      if [[ "$(stat -c %s "${file}" 2>/dev/null || echo 0)" -lt $(( need_mb * 1024 * 1024 / 2 )) ]]; then
        echo_content red "---> Create swapfile failed (not enough space?), swap skipped"
        rm -f "${file}" 2>/dev/null
        return 0
      fi
    fi
    chmod 600 "${file}" 2>/dev/null
    mkswap "${file}" >/dev/null 2>&1
    if ! swapon "${file}" 2>/dev/null; then
      echo_content red "---> swapon ${file} failed (maybe unsupported in this container/VM), swap skipped"
      rm -f "${file}" 2>/dev/null
      return 0
    fi
  fi

  # 开机自动挂载（去重，避免多次运行堆叠）
  if ! grep -qE "^[^#[:space:]]*[[:space:]]*${file}[[:space:]]+none[[:space:]]+swap" /etc/fstab 2>/dev/null; then
    echo "${file} none swap sw 0 0" >>/etc/fstab
  fi

  # 降低交换倾向：尽量用内存，实在不够才落到 swap
  # 写 sysctl.d（Debian/Ubuntu 由 systemd-sysctl 统一加载，/etc/sysctl.conf 在新系统已废弃）
  # 文件名用 9999- 前缀，保证排在机器上已有的 99-xxx / 999-xxx 之后，不被别的文件覆盖
  echo 'vm.swappiness=10' >/etc/sysctl.d/9999-tp-swap.conf
  rm -f /etc/sysctl.d/99-tp-swap.conf 2>/dev/null
  # 旧文件里若已有该键，同步改写，避免两处取值冲突
  if grep -qE '^[[:space:]]*vm\.swappiness' /etc/sysctl.conf 2>/dev/null; then
    sed -i 's/^[[:space:]]*vm\.swappiness.*/vm.swappiness=10/' /etc/sysctl.conf
  fi
  sysctl -p /etc/sysctl.d/9999-tp-swap.conf >/dev/null 2>&1 ||
    sysctl -w vm.swappiness=10 >/dev/null 2>&1
  echo_content skyBlue "---> Swap ready: $(free -m | awk '/^Swap:/{print $2"MB total, "$3"MB used"}'), swappiness=$(cat /proc/sys/vm/swappiness 2>/dev/null)"
}

# Network acceleration: install BBRv3 (XanMod kernel)
install_bbr() {
  echo_content green "---> Network acceleration: BBRv3 (XanMod kernel)"
  echo_content yellow "This replaces the kernel and needs one reboot; node connections drop briefly."

  local bbr_confirm
  if ! read -r -p "Install BBRv3 kernel now? (y/N): " bbr_confirm; then
    return 0
  fi
  if [[ ! "${bbr_confirm}" =~ ^[Yy] ]]; then
    echo_content skyBlue "---> Skip BBRv3"
    return 0
  fi

  if [[ ! -f /etc/debian_version ]]; then
    echo_content red "---> Only Debian/Ubuntu is supported by this step"
    return 0
  fi

  apt-get update -y >/dev/null 2>&1
  apt-get install -y curl gnupg ca-certificates >/dev/null 2>&1

  # XanMod 官方仓库地址在国内/香港经常被挡，默认走清华镜像，可用 XANMOD_MIRROR 覆盖
  local xanmod_mirror="${XANMOD_MIRROR:-https://mirrors.tuna.tsinghua.edu.cn/xanmod}"
  local os_codename
  os_codename=$(. /etc/os-release && echo "${VERSION_CODENAME:-}")
  [[ -z "${os_codename}" ]] && os_codename=$(lsb_release -sc 2>/dev/null)
  if [[ -z "${os_codename}" ]]; then
    echo_content red "---> Cannot detect the distribution codename, skip BBRv3"
    return 0
  fi

  curl -fsSL --max-time 30 https://dl.xanmod.org/archive.key |
    gpg --dearmor --yes -o /usr/share/keyrings/xanmod-archive-keyring.gpg || {
    echo_content red "---> Download XanMod signing key failed, skip BBRv3"
    return 0
  }
  echo "deb [signed-by=/usr/share/keyrings/xanmod-archive-keyring.gpg] ${xanmod_mirror} ${os_codename} main" \
    >/etc/apt/sources.list.d/xanmod-release.list
  apt-get update -y >/dev/null 2>&1

  # 按 CPU 指令集选包：x86-64-v3 -> x64v3
  local cpu_level
  cpu_level=$(/lib64/ld-linux-x86-64.so.2 --help 2>/dev/null | grep -o 'x86-64-v[1-4]' | tail -1)
  [[ -z "${cpu_level}" ]] && cpu_level=x86-64-v2
  cpu_level=${cpu_level/x86-64-/x64}

  local kernel_pkg
  kernel_pkg=$(apt-cache pkgnames | grep -E '^linux-image-' | grep -F -- "-${cpu_level}-xanmod" | sort -V | tail -1)
  if [[ -z "${kernel_pkg}" ]]; then
    echo_content red "---> No XanMod kernel package found for ${cpu_level}, skip BBRv3"
    return 0
  fi

  echo_content yellow "---> Installing ${kernel_pkg}"
  if apt-get install -y "${kernel_pkg}"; then
    cat >/etc/sysctl.d/99-bbr.conf <<'EOF'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
    echo_content skyBlue "---> BBRv3 kernel installed: ${kernel_pkg}"
    echo_content yellow "---> Reboot when convenient: reboot"
    echo_content yellow "      After reboot check: uname -r && sysctl net.ipv4.tcp_congestion_control"
  else
    echo_content red "---> XanMod installation failed, kernel unchanged"
  fi
}

main() {
  cd "$HOME" || exit 0
  init_var
  mkdir_tools
  check_sys
  depend_install
  refresh_latest_versions
  while true; do
  clear
  local os_now ui_tag panel_tag core_tag
  os_now=$(os_pretty_name)
  ui_tag=$(installed_tag trojan-panel-ui)
  panel_tag=$(installed_tag trojan-panel)
  core_tag=$(installed_tag trojan-panel-core)
  echo_content red "\n=============================================================="
  echo_content skyBlue "System Required: Debian 10+/Ubuntu 18+/CentOS 7+    Current: ${os_now}"
  echo_content skyBlue "Script: v${SCRIPT_VERSION}    Swap target: ${TP_SWAP_SIZE}MB (auto on core install)"
  echo_content skyBlue "Version: ui ${ui_tag:-none} | panel ${panel_tag:-none} | core ${core_tag:-none}    Latest: ui ${trojan_panel_ui_latest_version} | panel ${trojan_panel_latest_version} | core ${trojan_panel_core_latest_version}"
  echo_content skyBlue "Description: One click Install Trojan Panel server (fork maintained by silin12)"
  echo_content skyBlue "Author: jonssonyan <https://jonssonyan.com>"
  echo_content skyBlue "Github: https://github.com/silin12/install-script"
  echo_content skyBlue "Docs: https://silin12.github.io"
  echo_content red "\n=============================================================="
  echo_content yellow "1. Install Trojan Panel Frontend"
  echo_content yellow "2. Install Trojan Panel Backend"
  echo_content yellow "3. Install Trojan Panel Core"
  echo_content yellow "4. Install Caddy2+https"
  echo_content yellow "5. Install Nginx"
  echo_content yellow "6. Install MariaDB"
  echo_content yellow "7. Install Redis"
  echo_content green "\n=============================================================="
  echo_content yellow "8. Update Trojan Panel Frontend"
  echo_content yellow "9. Update Trojan Panel Backend"
  echo_content yellow "10. Update Trojan Panel Core"
  echo_content green "\n=============================================================="
  echo_content yellow "11. Uninstall Trojan Panel Frontend"
  echo_content yellow "12. Uninstall Trojan Panel Backend"
  echo_content yellow "13. Uninstall Trojan Panel Core"
  echo_content yellow "14. Uninstall Caddy2+https"
  echo_content yellow "15. Uninstall Nginx"
  echo_content yellow "16. Uninstall MariaDB"
  echo_content yellow "17. Uninstall Redis"
  echo_content yellow "18. Uninstall all Trojan Panel related containers"
  echo_content green "\n=============================================================="
  echo_content yellow "19. Modify Trojan Panel Frontend port"
  echo_content yellow "20. Refresh Redis cache"
  echo_content yellow "21. Replace certificate"
  echo_content yellow "22. Forgot sysadmin password"
  echo_content green "\n=============================================================="
  echo_content yellow "23. Fault detection"
  echo_content yellow "24. Log query"
  echo_content yellow "25. Version query"
  echo_content yellow "26. Install DB Guard (whitelist + firewall for 9507/6378)"
  echo_content yellow "27. Install BBRv3 kernel (XanMod)"
  echo_content yellow "28. Install/Update backup sidecar (定时备份 + 数据库恢复)"
  if ! read -r -p "Please choose (type 0 to exit): " selectInstall_type; then echo; exit 0; fi
  case ${selectInstall_type} in
  1)
    install_docker
    install_reverse_proxy
    install_cert
    install_trojan_panel_ui
    install_dbguard
    install_tp_backup
    ;;
  2)
    install_docker
    install_mariadb
    install_redis
    install_trojan_panel
    register_panel_server
    ;;
  3)
    install_docker
    install_reverse_proxy
    install_cert
    install_trojan_panel_core
    setup_swap
    install_bbr
    ;;
  4)
    install_docker
    install_caddy2
    ;;
  5)
    install_docker
    install_nginx
    ;;
  6)
    install_docker
    install_mariadb
    ;;
  7)
    install_docker
    install_redis
    ;;
  8)
    update_trojan_panel_ui
    ;;
  9)
    update_trojan_panel
    ;;
  10)
    update_trojan_panel_core
    ;;
  11)
    uninstall_trojan_panel_ui
    ;;
  12)
    uninstall_trojan_panel
    ;;
  13)
    uninstall_trojan_panel_core
    ;;
  14)
    uninstall_caddy2
    ;;
  15)
    uninstall_nginx
    ;;
  16)
    uninstall_mariadb
    ;;
  17)
    uninstall_redis
    ;;
  18)
    uninstall_all
    ;;
  19)
    update_trojan_panel_ui_port
    ;;
  20)
    redis_flush_all
    ;;
  21)
    change_cert
    ;;
  22)
    forget_pass
    ;;
  23)
    failure_testing
    ;;
  24)
    log_query
    ;;
  25)
    version_query
    ;;
  26)
    install_dbguard
    ;;
  27)
    install_bbr
    ;;
  28)
    install_tp_backup
    ;;
  0|q|quit|exit)
    echo_content skyBlue "Bye."
    exit 0
    ;;
  *)
    echo_content red "No such option"
    ;;
  esac

  echo
  if ! read -r -p "Press Enter to return to the main menu, or input q and Enter to quit: " back_to_menu; then
    echo
    exit 0
  fi
  if [[ "${back_to_menu}" == "q" || "${back_to_menu}" == "quit" || "${back_to_menu}" == "exit" ]]; then
    echo_content skyBlue "Bye."
    exit 0
  fi
  done
}

main
