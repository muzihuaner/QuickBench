#!/bin/bash
# QuickBench跑分 Linux性能测试一键脚本
# Author:muzihuaner <https://github.com/muzianer>

#=============== 标准字体颜色定义 ===============
_red() {
  printf '\033[0;31m%b\033[0m' "$1"
  echo
}
_green() {
  printf '\033[0;32m%b\033[0m' "$1"
  echo
}
_yellow() {
  printf '\033[0;33m%b\033[0m' "$1"
  echo
}
_blue() {
  printf '\033[0;36m%b\033[0m' "$1"
  echo
}

#=============== 核心功能 ===============
sysinfo() {
    _blue "==================== 系统信息检测 ===================="
    # 系统发行版
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        OS="$NAME $VERSION_ID"
    elif command -v lsb_release &>/dev/null; then
        OS=$(lsb_release -d | awk -F': ' '{print $2}')
    else
        OS=$(uname -s)
    fi
    # 内核版本+系统架构
    KERNEL=$(uname -r)
    ARCH=$(uname -m)
    # CPU信息
    CPU_MODEL=$(grep "model name" /proc/cpuinfo | head -1 | awk -F': ' '{print $2}' | sed 's/^ *//g')
    CPU_CORES=$(grep -c "^processor" /proc/cpuinfo)
    CPU_FREQ=$(grep "cpu MHz" /proc/cpuinfo | head -1 | awk -F': ' '{print $2}' | awk '{printf "%.2f", $1}')
    # 内存信息(总内存/可用内存)
    MEM_TOTAL=$(free -h | grep Mem | awk '{print $2}')
    MEM_AVAIL=$(free -h | grep Mem | awk '{print $7}')
    # 磁盘信息(根分区总容量/可用容量)
    DISK_TOTAL=$(df -h / | grep / | awk '{print $2}')
    DISK_FREE=$(df -h / | grep / | awk '{print $4}')
    # 系统运行时间+负载
    UPTIME=$(uptime -p | sed 's/up //g')
    LOAD=$(uptime | awk -F'load average: ' '{print $2}')

    # 打印系统信息
    _green "系统发行版：$OS"
    _green "内核版本   ：$KERNEL ($ARCH)"
    _green "CPU 型号   ：$CPU_MODEL"
    _green "CPU 核心数 ：$CPU_CORES 核 | 主频：$CPU_FREQ MHz"
    _green "内存总大小 ：$MEM_TOTAL | 可用内存：$MEM_AVAIL"
    _green "磁盘总容量 ：$DISK_TOTAL | 根分区可用：$DISK_FREE"
    _green "运行时长   ：$UPTIME"
    _green "系统负载   ：$LOAD"
    _blue "======================================================"
    echo
}

environmentaltest() {
  #检查关键程序是否存在
  commands=("bc" "awk" "pkill" "dd" "lsblk" "free" "df")
  pass=1
  for command in "${commands[@]}"; do
    if ! command -v "$command" >/dev/null 2>&1; then
      _red "$command 命令不存在,请自行安装"
      pass=0
    fi
  done
  if [[ "$pass" == 0 ]]; then
    exit 0
  fi

  # 退出脚本时清理所有子进程
  cleanup() {
    pkill -P $$ >/dev/null 2>&1
    rm -rf "$results_dir" >/dev/null 2>&1
    exit 0
  }
  trap cleanup INT TERM EXIT

}

#CPU测试
cpu_model=$(grep "model name" /proc/cpuinfo | head -1 | awk -F': ' '{print $2}' | sed 's/^ *//g')
cpu_cores=$(grep -c "^processor" /proc/cpuinfo)
cpu_freq=$(grep "cpu MHz" /proc/cpuinfo | head -1 | awk -F': ' '{print $2}' | awk '{printf "%.2f", $1}')

# 初始化分数
single_core_score=0
multi_core_score=0

# 测试时间（秒）
test_duration=5

# 定义整数运算
integer_test() {
  local iterations=0
  local start_time=$(date +%s)
  while (($(date +%s) - start_time < test_duration)); do
    result=$((123456 * 789 + 98765 / 123 - 45678))
    ((iterations++))
  done
  echo $iterations
}

# 定义浮点运算
float_test() {
  local iterations=0
  local start_time=$(date +%s)
  while (($(date +%s) - start_time < test_duration)); do
    result=$(echo "scale=5; 123.456 * 7.89 + 9.876 / 1.23 - 4.567" | bc)
    ((iterations++))
  done
  echo $iterations
}

# 定义累加运算
accumulation_test() {
  local iterations=0
  local sum=0
  local start_time=$(date +%s)
  while (($(date +%s) - start_time < test_duration)); do
    sum=$((sum + iterations))
    ((iterations++))
  done
  echo $iterations
}

# 单核测试
single_core_test() {
  _blue "-> 正在进行单核测试..."
  int_single=$(integer_test)
  float_single=$(float_test)
  accum_single=$(accumulation_test)
  single_core_score=$((int_single + float_single + accum_single))
  echo "单核测试完成：整数运算=$int_single, 浮点运算=$float_single, 累加运算=$accum_single, 单核得分=$single_core_score"

}

# 多核测试
multi_core_test() {
  _blue "-> 正在进行多核测试..."
  local total_int=0
  local total_float=0
  local total_accum=0

  # 保存子进程PID和结果文件
  pids=()
  results_dir=$(mktemp -d)

  # 多核整数测试
  for ((i = 0; i < cpu_cores; i++)); do
    (integer_test >"$results_dir/int_$i") &
    pids+=($!)
  done
  for pid in "${pids[@]}"; do
    wait $pid
  done
  for ((i = 0; i < cpu_cores; i++)); do
    total_int=$((total_int + $(cat "$results_dir/int_$i")))
  done

  # 多核浮点测试
  pids=()
  for ((i = 0; i < cpu_cores; i++)); do
    (float_test >"$results_dir/float_$i") &
    pids+=($!)
  done
  for pid in "${pids[@]}"; do
    wait $pid
  done
  for ((i = 0; i < cpu_cores; i++)); do
    total_float=$((total_float + $(cat "$results_dir/float_$i")))
  done

  # 多核累加测试
  pids=()
  for ((i = 0; i < cpu_cores; i++)); do
    (accumulation_test >"$results_dir/accum_$i") &
    pids+=($!)
  done
  for pid in "${pids[@]}"; do
    wait $pid
  done
  for ((i = 0; i < cpu_cores; i++)); do
    total_accum=$((total_accum + $(cat "$results_dir/accum_$i")))
  done

  # 删除临时结果文件
  rm -rf "$results_dir"

  multi_core_score=$((total_int + total_float + total_accum))
  echo "多核测试完成：整数运算=$total_int, 浮点运算=$total_float, 累加运算=$total_accum, 多核得分=$multi_core_score"

}

#=============== 内存真实读写测试===============
memtest() {
  _blue "2. 内存真实读写速度测试..."
  # 参数设置
  mem_size=512  # 每次测试的数据块大小（MB），优化后降低内存占用
  num_loops=50
  mem_tmp=$(mktemp -d)
  mount -t tmpfs tmpfs "$mem_tmp" >/dev/null 2>&1

  # 开始测试内存读写速度
  start_time_mem=$(date +%s.%N)
  for ((i = 1; i <= num_loops; i++)); do
    dd if=/dev/zero of="$mem_tmp/test.bin" bs=$((1024 * 1024)) count=$mem_size oflag=direct >/dev/null 2>&1
    dd if="$mem_tmp/test.bin" of=/dev/null bs=$((1024 * 1024)) count=$mem_size iflag=direct >/dev/null 2>&1
    rm -f "$mem_tmp/test.bin"
  done
  end_time_mem=$(date +%s.%N)

  # 运算内存读取性能
  mem_read_time=$(echo "$end_time_mem - $start_time_mem" | bc)
  total_size=$(echo "$mem_size * $num_loops * 2" | bc)                      # 读+写 总数据量
  mem_read_speed=$(echo "scale=2; ($total_size / $mem_read_time)" | bc)     # 每秒读写MB
  mem_read_score=$(echo "scale=2; $mem_read_speed * 2" | bc)
  mem_read_score=$(awk '{print int($1)}' <<<"$mem_read_score")
  
  # 清理内存挂载点
  umount "$mem_tmp" >/dev/null 2>&1
  rm -rf "$mem_tmp"
  
  echo "内存读写速度：$mem_read_speed MB/s 得分：$mem_read_score"
}

#=============== 磁盘测速 ===============
disktest() {
  _blue "3. 磁盘顺序读取测试..."
  # 获取所有块设备的详细信息
  disk_info=$(lsblk -o NAME,RM,TYPE)
  disk_devices=()
  while IFS= read -r line; do
    if [[ $line == NAME* ]]; then
      continue
    fi
    device_name=$(echo $line | awk '{print $1}')
    device_type=$(echo $line | awk '{print $3}')
    if [[ $device_type == "disk" ]]; then
      disk_devices+=($device_name)
    fi
  done <<<"$disk_info"

  if [ ${#disk_devices[@]} -eq 0 ]; then
    _yellow "未找到磁盘设备，磁盘得分记0"
    disk_score=0
    return 0
  fi

  # 选择第一个磁盘设备进行测试
  first_disk_device=${disk_devices[0]}
  start_time_disk=$(date +%s.%N)
  dd if=/dev/"$first_disk_device" of=/dev/null bs=1M count=4096 iflag=direct 2>/dev/null
  end_time_disk=$(date +%s.%N)
  disk_time=$(echo "$end_time_disk - $start_time_disk" | bc)
  disk_speed=$(echo "scale=2; (4096 / $disk_time)" | bc)
  disk_score=$(echo "scale=2; $disk_speed * 80" | bc)

  disk_score=$(awk '{print int($1)}' <<<"$disk_score")
  echo "测试磁盘设备：/dev/$first_disk_device"
  echo "磁盘读取速度：$disk_speed MB/s 得分：$disk_score"
  echo
}

# 主程序入口
environmentaltest

cat << "EOF"
  ____       _      _    ____                  _     
/   __ \ _   (_) ___| | _| __ )  ___ _ __   ___| |__  
| |  | | | | | |/ __| |/ /  _ \ / _ \ '_ \ / __| '_ \ 
| |__| | |_| | | (__|   <| |_) |  __/ | | | (__| | | |
 \___\_\\__,_|_|\___|_|\_\____/ \___|_| |_|\___|_| |_|
                                                     
EOF

# 系统信息检测
sysinfo

_blue "1. CPU 性能测试..."
echo
# cpu测试
single_core_test
multi_core_test

multi_core_adjusted=$((multi_core_score))
cpu_total_score=$((single_core_score + multi_core_adjusted))

#内存测试
memtest
#硬盘测试
disktest

# 计算总分
total_score=$((cpu_total_score + mem_read_score + disk_score))

# 展示结果
_yellow "==================== 最终测试结果 ===================="
_green "CPU 得分：$cpu_total_score (单核：$single_core_score | 多核：$multi_core_adjusted)"
_green "内存得分：$mem_read_score"
_green "硬盘得分：$disk_score"
echo
_red   "○ 综合性能总分数： $total_score"
_yellow "======================================================"
