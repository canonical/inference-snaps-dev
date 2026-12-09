#!/bin/bash -eu

if [[ -z "${INSTALL_NVIDIA_DRIVER_VERSION}" ]]; then
  echo "INSTALL_NVIDIA_DRIVER_VERSION is not set; skipping NVIDIA driver installation"
  return 0
fi

_run_retry sudo apt-get update

echo "Preparing to install NVIDIA driver $INSTALL_NVIDIA_DRIVER_VERSION"
driver_version="$INSTALL_NVIDIA_DRIVER_VERSION"
if [[ "$driver_version" == "latest" ]]; then
  driver_package=$(_run "apt list 'nvidia-driver-*' 2>/dev/null | grep -E '^nvidia-driver-[0-9]+/' | tail -n1 | cut -d/ -f1")
  echo "Resolved latest NVIDIA driver package: $driver_package"
  if [[ ! "$driver_package" =~ ^nvidia-driver-([0-9]+)$ ]]; then
    echo "Could not resolve the latest NVIDIA driver package from apt list"
    exit 1
  fi
  driver_version="${BASH_REMATCH[1]}"
fi

echo "::group::Installing NVIDIA driver $driver_version"

_run_retry sudo apt-get install -y pciutils

# NVSwitch systems with A100 or H100 NVSwitches (HGX A100/H100/H200) need the server driver with
# Fabric Manager and NSCQ. 
#
# Fourth-generation NVSwitches (HGX B100/B200/B300) are not exposed as PCI devices, so they
# are not detected here; they need a different setup (NVLSM, OFED) that this script doesn't cover.
# https://docs.nvidia.com/datacenter/tesla/fabric-manager-user-guide/index.html#gpu-baseboard-topologies
if _run "lspci | grep -qE '(A100|H100) NVSwitch'"; then
  echo "NVSwitch detected; installing server driver with Fabric Manager"
  _run_retry sudo apt-get install -y \
    nvidia-driver-"$driver_version"-server \
    nvidia-fabricmanager-"$driver_version" \
    libnvidia-nscq-"$driver_version"
else
  _run_retry sudo apt-get install -y nvidia-driver-"$driver_version"
fi

# Reboot the device to load NVIDIA drivers
# In background to avoid breaking the SSH connection prematurely
echo "Rebooting the device"
ssh "$DEVICE_USER"@"$DEVICE_IP" "(sleep 3 && sudo reboot) &"

# Wait for shutdown to happen
sleep 10

# Wait for reboot
wait-for-ssh --allow-degraded --times 15 --delay 60 || exit 1
echo "::endgroup::"
