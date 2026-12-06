# Ubuntu Server NVIDIA 驱动、CUDA 与 Docker GPU 安装教程

适用范围：Ubuntu Server 22.04 / 24.04 LTS，物理服务器或已获得 NVIDIA GPU 直通的虚拟机。以下以 x86_64、580 系列驱动、CUDA 12.8 / 13.0 为示例，并非所有 GPU 的固定推荐版本。所有安装方式均应根据实际硬件和软件源选择。

## 1. 安装前检查

```bash
sudo apt update
sudo apt install pciutils ubuntu-drivers-common -y

# 查看显卡型号
lspci | grep -i nvidia
# 查看设备 ID 和当前驱动
lspci -nnk -d 10de:
# 查看系统、架构和内核
cat /etc/os-release
uname -m
uname -r
# 查看已有驱动
command -v nvidia-smi && nvidia-smi
dpkg -l | grep -E 'nvidia|cuda'
```

例如 RTX 4090 的 PCI 设备可能显示 `AD102 [GeForce RTX 4090]`。如果无法检测到 GPU，应先检查硬件、云服务器 GPU 分配或 PCI 直通，而不是直接安装驱动。vGPU 环境应按云厂商要求选择 guest driver。

检查 Secure Boot（UEFI 环境）：

```bash
sudo apt install mokutil -y
mokutil --sb-state
```

远程服务器重启前应确认具备云控制台或其他恢复访问方式。

## 2. 根据显卡选择驱动

```bash
# 通用驱动及推荐信息
ubuntu-drivers devices
ubuntu-drivers list
# GPU 计算场景（AI、CUDA、科学计算）
ubuntu-drivers list --gpgpu
```

`--gpgpu` 区分用途，而非 Ubuntu Desktop / Server 系统类型。如果输出为空，检查 GPU、APT 软件源中的 restricted 组件及对应内核支持。

### 2.1 驱动包类型

| 软件包示例 | 含义 |
|---|---|
| nvidia-driver-580 | 通用版，闭源内核模块 |
| nvidia-driver-580-open | 通用版，开源内核模块 |
| nvidia-driver-580-server | 服务器计算版，闭源内核模块 |
| nvidia-driver-580-server-open | 服务器计算版，开源内核模块 |
| nvidia-headless-no-dkms-595-server-open | 无图形界面的计算驱动元包，不依赖 DKMS，需另有内核模块 |
| libnvidia-compute-595-server | 用户空间计算库（CUDA Driver API、NVML 等） |
| nvidia-utils-580-server | 服务器版管理工具，包含 nvidia-smi |
| nvidia-dkms-580-server-open | 本地编译服务器版开源内核模块 |

`open` 指 GPU 内核模块开源，用户空间驱动并非全部开源。

### 2.2 GPU 架构与内核模块

| 架构 | 常见型号 | 选择原则 |
|---|---|---|
| Kepler | K80、部分 GTX 600/700 | 旧版兼容闭源驱动 |
| Maxwell | GTX 900、M40 | 兼容闭源驱动 |
| Pascal | GTX 1080、P40、P100 | 兼容闭源驱动 |
| Volta | V100 | 兼容闭源驱动 |
| Turing | RTX 20、GTX 16、T4 | 支持开源和闭源模块 |
| Ampere | RTX 30、A100、A10 | 优先考虑开源模块 |
| Ada Lovelace | RTX 40、L4、L40S | 优先考虑开源模块 |
| Hopper | H100、H200 | 优先考虑开源模块 |
| Blackwell | RTX 50、B200 | 使用兼容开源模块 |

Turing 之前不支持 NVIDIA 开源 GPU 内核模块。最终选择还需要结合软件源、应用要求、CUDA 兼容性和厂商支持周期；旧 GPU 不应盲目选择最新驱动。

## 3. 安装驱动：方法一（推荐，自动选择）

以下方法任选其一，不需要全部执行。

```bash
# AI / GPU 计算服务器
sudo ubuntu-drivers install --gpgpu
# 或者：桌面通用用途
# sudo ubuntu-drivers install
```

如果需要指定版本，先确认该版本出现在检测列表中，例如：

```bash
sudo ubuntu-drivers install --gpgpu nvidia:580-server-open
sudo apt install nvidia-utils-580-server
```

如果系统工具版本不接受指定分支语法，可使用下一节的 APT 手动安装方式。

### 3.1 自动安装后补充管理工具（必查）

`ubuntu-drivers install --gpgpu` 可能安装 Headless 驱动而不安装 `nvidia-smi`。先确认实际安装的分支，而不是固定选择 580 或 595：

```bash
dpkg -l | grep -E 'nvidia-headless|nvidia-driver|libnvidia-compute|nvidia-utils'
```

| 实际驱动分支（示例） | 对应管理工具 |
|---|---|
| 580 / 580-open | `nvidia-utils-580` |
| 580-server / 580-server-open | `nvidia-utils-580-server` |
| 595 / 595-open | `nvidia-utils-595` |
| 595-server / 595-server-open | `nvidia-utils-595-server` |

`open` 不改变 utils 包名；`server` 则必须对应。以实际安装的 595-server 为例：

```bash
sudo apt update
apt-cache policy nvidia-utils-595-server
# 确认候选版本与已安装计算库、驱动版本一致后执行
sudo apt install nvidia-utils-595-server
```

如果候选版本不一致，先检查软件源及依赖，不要强制安装旧版本。其他分支按上表替换软件包名。

安装完成后重启并验证：

```bash
sudo reboot
```

重新登录后执行 `nvidia-smi`。

## 4. 安装驱动：方法二（APT 手动安装预编译模块）

适用于 Ubuntu 标准内核存在对应预编译 NVIDIA 模块的场景。预编译模块由 Ubuntu 提供，不需要本地 GCC 编译。下列示例选择 580-server-open；如选择其他类型，应统一替换分支后缀。

```bash
apt-cache policy nvidia-driver-580-server-open
apt-cache policy linux-modules-nvidia-580-server-open-$(uname -r)
```

确认当前内核对应模块存在候选版本后：

```bash
sudo apt install linux-modules-nvidia-580-server-open-$(uname -r)
sudo apt install nvidia-driver-580-server-open nvidia-utils-580-server
```

建议同时安装与实际内核系列匹配的模块元包，以便内核升级时跟进模块。例如，Ubuntu 22.04 HWE generic 内核可能使用：

```bash
apt-cache policy linux-modules-nvidia-580-server-open-generic-hwe-22.04
# 确认与当前内核系列匹配且存在候选版本后执行：
sudo apt install linux-modules-nvidia-580-server-open-generic-hwe-22.04
```

不同 Ubuntu 版本或云内核（如 AWS、Azure）使用不同元包，不要直接套用上述 HWE 示例。

```bash
sudo reboot
```

辅助查询命令：

```bash
apt search nvidia-driver | grep -E '^nvidia-driver-'
apt-cache policy nvidia-driver-580-server-open
```

APT 搜索只能证明软件包存在，不证明显卡兼容；部分旧驱动包还是过渡包。

通常不需要添加 `ppa:graphics-drivers/ppa`。只有官方源无法满足明确需求时，才考虑额外软件源，并检查软件包来源、依赖及维护风险。

## 5. 安装驱动：方法三（DKMS 本地编译）

适用于没有对应预编译模块的内核或明确需要本地编译的场景。与方法二是替代方案，不应无目的地混用同一内核的两种模块提供方式。

### 5.1 安装编译环境

```bash
sudo apt update
sudo apt install build-essential dkms linux-headers-$(uname -r) -y
cat /proc/version
gcc --version
```

如果头文件不可用，先解决内核及软件源匹配问题。不要默认固定 GCC 12；根据内核编译环境和具体错误选择编译器。

### 5.2 安装 DKMS 与完整驱动

```bash
sudo apt install nvidia-dkms-580-server-open
sudo apt install nvidia-driver-580-server-open nvidia-utils-580-server
dkms status
```

安装 DKMS 包通常会自动触发编译，无须手动写死完整版本号或重复执行 `dkms install`。如果之前已安装其他模块类型，应先检查包依赖和切换方案，避免冲突。

```bash
sudo reboot
```

### 5.3 DKMS 编译失败时

```bash
dkms status
sudo dkms autoinstall -k "$(uname -r)"
sudo find /var/lib/dkms -name make.log
```

根据实际日志解决缺失头文件、编译器不兼容或驱动不支持当前内核等问题。

如果确实需要指定 GCC（例如已确认应使用 GCC 12），可使用下面的故障处理示例，模块名称、完整版本号必须从 `dkms status` 获取：

```bash
sudo apt install gcc-12
# 仅为示例，必须替换成实际模块名与版本
sudo env CC=/usr/bin/gcc-12 dkms install -m nvidia -v 580.159.03 -k "$(uname -r)"
```

`-m` 是模块名，`-v` 是完整版本，`-k` 是目标内核。`--force` 仅在确认需要覆盖已有构建时使用；服务器版的 DKMS 模块名称可能不同。

## 6. 验证驱动

```bash
nvidia-smi
nvidia-smi -L
lsmod | grep nvidia
cat /proc/driver/nvidia/version
modinfo -F version nvidia
```

实时监控：

```bash
watch -n 1 nvidia-smi
```

原教程中的实际 A100 安装记录（摘录）：

```text
NVIDIA-SMI 580.159.03   Driver Version: 580.159.03   CUDA Version: 13.0
GPU 0: NVIDIA A100-SXM4-80GB
Memory-Usage: 4MiB / 81920MiB
```

能正确显示 GPU、驱动及显存信息，说明驱动管理接口可正常访问 GPU，但并不能证明所有 CUDA 应用都能运行。

## 7. 常见故障排查

### 7.1 nvidia-smi 不存在

如果重启后出现 `Command 'nvidia-smi' not found`，不要直接根据系统提示随机安装一个版本的 utils。该错误不代表内核驱动一定安装失败。

```bash
# 查看已安装的驱动及计算库
dpkg -l | grep -E 'nvidia-headless|nvidia-driver|libnvidia-compute|nvidia-utils|linux-modules-nvidia|nvidia-dkms'
# 查看已加载的内核模块及版本
lsmod | grep nvidia
cat /proc/driver/nvidia/version
# 确认 GPU 实际绑定的驱动
lspci -nnk -d 10de:
```

如果 NVIDIA 模块已加载，且设备显示 `Kernel driver in use: nvidia`，优先检查管理工具是否缺失。仅安装 utils 并不等于安装完整驱动。

#### 实际案例：Ubuntu 24.04 自动安装 595-server-open

执行 `sudo ubuntu-drivers install --gpgpu` 并重启后，`nvidia-smi` 不存在，但检查得到以下实际结果：

```text
nvidia_uvm           2076672  0
nvidia_drm            139264  0
nvidia_modeset       1748992  1 nvidia_drm
nvidia              14839808  2 nvidia_uvm,nvidia_modeset
video                  77824  1 nvidia_modeset
ecc                    45056  1 nvidia
```

内核驱动版本（摘录）：

```text
NVRM version: NVIDIA UNIX Open Kernel Module for x86_64  595.112.07
GCC version: gcc version 13.3.0 (Ubuntu 13.3.0-6ubuntu2~24.04.1)
```

已安装软件包（摘录）：

```text
ii  libnvidia-compute-595-server:amd64       595.112.07-0ubuntu0.24.04.1
ii  nvidia-headless-no-dkms-595-server-open  595.112.07-0ubuntu0.24.04.1
```

这说明内核模块已经加载，计算库已经安装，驱动为 595 系列服务器版开源内核模块。`no-dkms` 表示该元包不依赖 DKMS，可用 `dpkg -l | grep linux-modules-nvidia` 进一步确认预编译模块包。模块加载本身尚不能证明 GPU 已成功初始化。

系统最初提示的 utils 版本为 595.71.05，与当前 595.112.07 不一致，因此应先刷新软件源并检查候选版本：

```bash
sudo apt update
apt-cache policy nvidia-utils-595-server
```

确认候选版本为 `595.112.07-0ubuntu0.24.04.1`（或确认计划进行整套一致的驱动升级）后，安装对应管理工具：

```bash
sudo apt install nvidia-utils-595-server -y
nvidia-smi
```

如果只是补装匹配版本的管理工具，通常无需重启。如果升级了驱动或计算库，则可能需要重启以加载匹配的内核模块。若出现 `Driver/library version mismatch`，参见第 7.4 节。

本案例已确认模块和计算库状态，但尚未收到补装 utils 后的 `nvidia-smi` 输出，因此最终 GPU 验证仍待完成。无需仅因命令缺失就重新编译 DKMS、卸载驱动或修改 GRUB。

### 7.2 NVIDIA-SMI 无法与驱动通信

```bash
uname -r
lsmod | grep -E 'nvidia|nouveau'
modinfo nvidia
sudo modprobe nvidia
sudo journalctl -k -b | grep -iE 'nvidia|nouveau|NVRM|verification|lockdown'
```

按日志判断是模块缺失、Secure Boot、Nouveau 冲突还是硬件问题。不要默认禁用 Nouveau；确认为冲突且 NVIDIA 软件包没有自动处理时，再按 Ubuntu 官方指南进行处理并重建 initramfs。

### 7.3 Secure Boot

```bash
mokutil --sb-state
modinfo -F signer nvidia
```

使用 DKMS 时可能需要在重启后的 MOK Manager 界面注册密钥。远程服务器应预先准备控制台访问。不要默认关闭 Secure Boot。

### 7.4 驱动与用户空间库版本不匹配

遇到 `Failed to initialize NVML: Driver/library version mismatch` 时，先检查是否刚升级驱动，通常重启可以加载新模块。

```bash
cat /proc/driver/nvidia/version
dpkg -l | grep nvidia
sudo reboot
```

### 7.5 安装新内核后仍启动旧内核

```bash
uname -r
ls -lh /boot/vmlinuz-*
ls /lib/modules/
grep '^GRUB_DEFAULT=' /etc/default/grub
```

优先检查当前内核是否缺少 NVIDIA 模块，并根据第 4 或第 5 节安装对应模块。若确实是 GRUB 启动项问题，标准 Ubuntu GRUB 配置通常可使用 `GRUB_DEFAULT=0` 选择默认第一项（通常为最新内核）。先确认菜单结构与新内核可用性，再修改：

```bash
sudo cp /etc/default/grub /etc/default/grub.bak
sudoedit /etc/default/grub
```

设置：

```ini
GRUB_DEFAULT=0
```

```bash
sudo update-grub
# 确认无误且可通过控制台恢复后再重启
sudo reboot
```

不要使用 `grep ... | head -2 | tail -1` 自动推断最新内核，也不要默认永久固定具体内核版本。云服务器不一定使用标准 GRUB 启动方式。

## 8. 卸载 NVIDIA 驱动

先检查现有软件包及依赖。以下为卸载 580 系列的示例，通配符可能包含同版本 Fabric Manager 等组件，必须先审阅模拟结果。

```bash
dpkg -l | grep -E 'nvidia|cuda'
sudo apt -s purge '*nvidia*580*'
```

确认无误后执行：

```bash
sudo apt purge '*nvidia*580*'
sudo apt -s autoremove --purge
# 确认模拟结果后执行
sudo apt autoremove --purge
sudo update-initramfs -u
sudo reboot
```

不要默认执行 `apt purge '*nvidia*' '*cuda*'`：可能删除 CUDA、Container Toolkit、Fabric Manager 等仍需要的组件。若驱动原先通过 NVIDIA .run 安装，应使用对应卸载工具，而不是假设 APT 可以完整清理。

## 9. 安装 CUDA Toolkit（可选）

如果仅使用包含 CUDA Runtime 的 Docker 镜像运行 AI 应用，宿主机通常不需要完整 CUDA Toolkit。需要在宿主机使用 nvcc 编译 CUDA 程序时再安装。

`nvidia-smi` 的 CUDA Version 表示驱动支持的 CUDA API 版本，并不代表已经安装 Toolkit。实际选择还需考虑 GPU 架构、应用要求、最低驱动版本及 CUDA 兼容机制。原 A100 案例的 580.159.03 驱动可作为 CUDA 12.8 / 13.0 的示例。

### 9.1 方法一：NVIDIA 官方 APT 软件源（推荐）

以下是 Ubuntu 22.04 / 24.04 x86_64 的网络仓库配置示例。其他架构应使用官方下载页对应的安装指令。

```bash
. /etc/os-release
# 确认为 Ubuntu 22.04 或 24.04，且 uname -m 为 x86_64 后执行
CUDA_DISTRO="ubuntu${VERSION_ID//./}"
wget "https://developer.download.nvidia.com/compute/cuda/repos/${CUDA_DISTRO}/x86_64/cuda-keyring_1.1-1_all.deb"
sudo dpkg -i cuda-keyring_1.1-1_all.deb
sudo apt update
```

检查候选版本并模拟安装，确保不会意外替换已有驱动：

```bash
apt-cache policy cuda-toolkit-12-8 cuda-toolkit-13-0
sudo apt -s install cuda-toolkit-12-8
```

按需选择一个版本（也可共存）：

```bash
sudo apt install cuda-toolkit-12-8
# 或者：sudo apt install cuda-toolkit-13-0
```

使用版本化的 `cuda-toolkit-XX-X` 包。对于这里涉及的旧 CUDA 版本，不要随意使用可能同时引入驱动的 `cuda` 元包。

### 9.2 方法二：NVIDIA runfile 安装

与 APT 安装方式任选其一；避免同一个 Toolkit 版本被两种方式重复安装。以下保留原教程中的下载版本，仅安装 Toolkit，不重新安装驱动。

CUDA 12.8.1：

```bash
wget https://developer.download.nvidia.com/compute/cuda/12.8.1/local_installers/cuda_12.8.1_570.124.06_linux.run
sudo sh cuda_12.8.1_570.124.06_linux.run --toolkit --silent --toolkitpath=/usr/local/cuda-12.8
```

CUDA 13.0.1：

```bash
wget https://developer.download.nvidia.com/compute/cuda/13.0.1/local_installers/cuda_13.0.1_580.82.07_linux.run
sudo sh cuda_13.0.1_580.82.07_linux.run --toolkit --silent --toolkitpath=/usr/local/cuda-13.0
```

建议按官方历史版本页面确认安装包与校验值。`--toolkit` 仅安装 Toolkit，`--silent` 静默执行，`--toolkitpath` 指定目录。不要默认使用 `--override` 跳过检查；应先解决编译器或依赖问题。

### 9.3 方法三：Ubuntu 自带 CUDA 软件包

```bash
sudo apt update
apt-cache policy nvidia-cuda-toolkit
sudo apt -s install nvidia-cuda-toolkit
# 确认版本和依赖符合要求后执行
sudo apt install nvidia-cuda-toolkit
```

该方式受 Ubuntu 软件源版本限制，可能较旧，安装路径也可能不同于 NVIDIA 官方包。

## 10. 配置 CUDA 环境变量与多版本管理

如果只安装一个官方 Toolkit 版本，可在 `~/.bashrc` 末尾加入以下内容（以 12.8 为例）：

```bash
export CUDA_HOME=/usr/local/cuda-12.8
export PATH="$CUDA_HOME/bin:$PATH"
export LD_LIBRARY_PATH="$CUDA_HOME/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
```

不要同时追加多个 CUDA 版本的配置。对于 Ubuntu 自带软件包，应先确认实际安装路径，不要直接套用 `/usr/local/cuda-12.8`。

如果多个版本共存，可使用 `/usr/local/cuda` 软链接或由应用分别指定 `CUDA_HOME`。先查看链接：

```bash
ls -ld /usr/local/cuda
update-alternatives --display cuda
```

若由 alternatives 管理，使用：

```bash
sudo update-alternatives --config cuda
```

否则，在确认 `/usr/local/cuda` 是软链接或不存在、目标目录存在时，按需执行其中一条：

```bash
sudo ln -sfnT /usr/local/cuda-12.8 /usr/local/cuda
# 或者：sudo ln -sfnT /usr/local/cuda-13.0 /usr/local/cuda
```

将旧的 CUDA 环境变量配置替换为：

```bash
export CUDA_HOME=/usr/local/cuda
export PATH="$CUDA_HOME/bin:$PATH"
export LD_LIBRARY_PATH="$CUDA_HOME/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
```

重新登录终端以清除旧路径，或在干净的 shell 中加载配置：

```bash
source ~/.bashrc
readlink -f /usr/local/cuda
which nvcc
nvcc --version
```

全局软链接切换可能影响其他服务。多用户或多应用同时使用不同 CUDA 版本时，建议使用独立环境变量或容器。

## 11. 验证 CUDA 实际计算

`nvcc --version` 只验证编译器。进一步创建 `cuda_test.cu`，验证 GPU kernel 的执行与结果回传：

```cpp
#include <cstdio>
#include <cuda_runtime.h>

#define CHECK(call) do { \
    cudaError_t e = (call); \
    if (e != cudaSuccess) { \
        std::fprintf(stderr, "%s: %s\n", #call, cudaGetErrorString(e)); \
        return 1; \
    } \
} while (0)

__global__ void test(int* p) { *p = 42; }

int main() {
    int count = 0;
    CHECK(cudaGetDeviceCount(&count));
    if (count == 0) return 1;
    for (int i = 0; i < count; ++i) {
        cudaDeviceProp prop;
        CHECK(cudaGetDeviceProperties(&prop, i));
        std::printf("GPU %d: %s (SM %d.%d)\n", i, prop.name, prop.major, prop.minor);
        CHECK(cudaSetDevice(i));
        int *d = nullptr, result = 0;
        CHECK(cudaMalloc(&d, sizeof(int)));
        test<<<1, 1>>>(d);
        CHECK(cudaGetLastError());
        CHECK(cudaDeviceSynchronize());
        CHECK(cudaMemcpy(&result, d, sizeof(int), cudaMemcpyDeviceToHost));
        CHECK(cudaFree(d));
        if (result != 42) return 1;
    }
    std::puts("CUDA test passed");
    return 0;
}
```

编译运行（以下适用于示例中的 A100 / RTX 4090，其他 GPU 需根据架构调整）：

```bash
# A100：SM 8.0
nvcc -arch=sm_80 cuda_test.cu -o cuda_test
# RTX 4090：SM 8.9，使用下面命令替代上一条
# nvcc -arch=sm_89 cuda_test.cu -o cuda_test
./cuda_test
```

同一机器混合不同 GPU 架构时，应按需使用 `-gencode` 生成多个架构目标。预期输出包含 GPU 名称和 `CUDA test passed`。

## 12. 卸载 CUDA Toolkit

通过 APT 安装的版本：

```bash
sudo apt -s purge cuda-toolkit-12-8
sudo apt purge cuda-toolkit-12-8
sudo apt -s autoremove --purge
```

确认模拟结果后再清理不需要的依赖。通过 runfile 安装的版本使用对应卸载程序（只卸载需要删除的版本）：

```bash
sudo /usr/local/cuda-12.8/bin/cuda-uninstaller
# 或者：sudo /usr/local/cuda-13.0/bin/cuda-uninstaller
```

最后清理对应环境变量，并检查 `/usr/local/cuda` 软链接是否需要更新。APT 无法完整卸载 runfile 安装的文件。

## 13. Docker GPU 支持（可选）

宿主机安装 NVIDIA Driver、Docker Engine、NVIDIA Container Toolkit；容器镜像包含应用所需 CUDA Runtime、cuDNN、PyTorch 等库。宿主机无需额外安装完整 CUDA Toolkit 即可运行许多 GPU 容器。

### 13.1 安装 NVIDIA Container Toolkit

假设已安装 Docker Engine，且 `nvidia-smi` 正常。以下适用于标准 rootful Docker：

```bash
sudo apt install curl gpg -y
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | \
  sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg

curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | \
  sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | \
  sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list

sudo apt update
sudo apt install nvidia-container-toolkit -y
sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker
```

Docker 重启可能影响现有容器，请在维护窗口执行。Rootless Docker、特殊 OCI runtime 等场景需按对应官方文档配置。

### 13.2 验证容器能访问 GPU

```bash
sudo docker run --rm --gpus all ubuntu:24.04 nvidia-smi
```

该命令验证 GPU 设备及驱动接口的容器访问能力。实际部署时使用包含所需 CUDA Runtime 的兼容镜像，再执行应用级 GPU 测试。

## 14. 正常安装流程总结

```bash
sudo apt update
sudo apt install pciutils ubuntu-drivers-common -y
lspci | grep -i nvidia
uname -r
ubuntu-drivers list --gpgpu
sudo ubuntu-drivers install --gpgpu
# 确认实际安装的驱动分支
dpkg -l | grep -E 'nvidia-headless|nvidia-driver|libnvidia-compute'
# 以下仅为 595-server 分支示例，其他分支请替换
apt-cache policy nvidia-utils-595-server
# 确认版本一致后安装
sudo apt install nvidia-utils-595-server
sudo reboot
```

重启后执行 `nvidia-smi`。如果失败，进入第 7 节排查；只有存在相应需求时才安装 DKMS、CUDA Toolkit 或 NVIDIA Container Toolkit。

## 15. 官方参考文档

- [Ubuntu Server NVIDIA 驱动安装](https://ubuntu.com/server/docs/how-to/graphics/install-nvidia-drivers/)
- [NVIDIA 开源 GPU 内核模块](https://github.com/NVIDIA/open-gpu-kernel-modules)
- [NVIDIA Driver Installation Guide](https://docs.nvidia.com/datacenter/tesla/driver-installation-guide/)
- [CUDA Toolkit 下载](https://developer.nvidia.com/cuda-downloads)
- [CUDA Toolkit 历史版本](https://developer.nvidia.com/cuda-toolkit-archive)
- [CUDA Linux 安装指南](https://docs.nvidia.com/cuda/cuda-installation-guide-linux/)
- [CUDA 兼容性](https://docs.nvidia.com/deploy/cuda-compatibility/)
- [NVIDIA Container Toolkit 安装指南](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html)

> 修订说明：根据原教程及官方文档整理。保留原 A100 安装记录，删除冗长的历史软件包列表，将固定 GCC、强制 DKMS 和 GRUB 修改移至故障排查，并补充驱动选型、CUDA 官方 APT 安装和 Docker GPU 验证。示例命令未在实际 GPU 主机逐项重新执行；安装前请核对目标系统的软件包、内核和应用兼容性。

> 补充修订：根据 Ubuntu 24.04 上实际出现的 595-server-open Headless 安装记录，新增自动安装后管理工具检查、版本匹配与缺失 nvidia-smi 的处理流程。
