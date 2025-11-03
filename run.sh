#!/bin/bash

# Script to block or unblock USB storage devices or all USB devices on Linux
# Automatically detects Linux distribution and uses appropriate tools
# Works across all distributions and versions
# Requires root privileges

# Log file
LOG_FILE="/var/log/block_usb.log"

# Function to log messages
log_message() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"
}

# Check for root privileges
if [ "$EUID" -ne 0 ]; then
    log_message "Error: This script must be run as root (use sudo)."
    echo "Error: This script must be run as root (use sudo)."
    exit 1
fi

# Function to detect Linux distribution
detect_distro() {
    DISTRO="unknown"
    if [ -f /etc/os-release ]; then
        . /etc/os-release
        DISTRO="${ID:-unknown}"
        DISTRO_VERSION="${VERSION_ID:-unknown}"
        log_message "Detected distribution: $DISTRO $DISTRO_VERSION"
    elif command_exists lsb_release; then
        DISTRO=$(lsb_release -si 2>/dev/null | tr '[:upper:]' '[:lower:]')
        DISTRO_VERSION=$(lsb_release -sr 2>/dev/null)
        log_message "Detected distribution (via lsb_release): $DISTRO $DISTRO_VERSION"
    elif [ -f /etc/redhat-release ]; then
        DISTRO=$(cat /etc/redhat-release | awk '{print tolower($1)}')
        DISTRO_VERSION=$(cat /etc/redhat-release | grep -o '[0-9]\+\.[0-9]\+')
        log_message "Detected distribution (via redhat-release): $DISTRO $DISTRO_VERSION"
    else
        log_message "Warning: Unable to detect distribution. Assuming generic Linux."
    fi
}

# Function to check if a command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Function to update initramfs based on distro
update_initramfs() {
    case "$DISTRO" in
        ubuntu|debian|linuxmint|pop|kali)
            if command_exists update-initramfs; then
                log_message "Updating initramfs with update-initramfs for $DISTRO..."
                if update-initramfs -u; then
                    log_message "initramfs updated successfully."
                else
                    log_message "Error: Failed to update initramfs."
                    exit 1
                fi
            else
                log_message "Error: update-initramfs not found on $DISTRO."
                exit 1
            fi
            ;;
        rhel|centos|fedora|rocky|almalinux)
            if command_exists dracut; then
                log_message "Updating initramfs with dracut for $DISTRO..."
                if dracut -f; then
                    log_message "initramfs updated successfully."
                else
                    log_message "Error: Failed to update initramfs with dracut."
                    exit 1
                fi
            else
                log_message "Error: dracut not found on $DISTRO."
                exit 1
            fi
            ;;
        arch|manjaro)
            if command_exists mkinitcpio; then
                log_message "Updating initramfs with mkinitcpio for $DISTRO..."
                if mkinitcpio -P; then
                    log_message "initramfs updated successfully."
                else
                    log_message "Error: Failed to update initramfs with mkinitcpio."
                    exit 1
                fi
            else
                log_message "Error: mkinitcpio not found on $DISTRO."
                exit 1
            fi
            ;;
        *)
            log_message "Unknown distro, trying generic initramfs update..."
            if command_exists update-initramfs; then
                log_message "Using update-initramfs (generic)..."
                update-initramfs -u || { log_message "Error: Failed to update initramfs."; exit 1; }
            elif command_exists dracut; then
                log_message "Using dracut (generic)..."
                dracut -f || { log_message "Error: Failed to update initramfs with dracut."; exit 1; }
            elif command_exists mkinitcpio; then
                log_message "Using mkinitcpio (generic)..."
                mkinitcpio -P || { log_message "Error: Failed to update initramfs with mkinitcpio."; exit 1; }
            else
                log_message "Warning: No initramfs update tool found. Changes may not persist after reboot."
            fi
            ;;
    esac
}

# Function to block USB storage
block_usb_storage() {
    log_message "Blocking USB storage devices on $DISTRO..."

    # Create blacklist file for usb-storage
    echo "install usb-storage /bin/true" > /etc/modprobe.d/disable-usb-storage.conf
    if [ $? -eq 0 ]; then
        log_message "Created /etc/modprobe.d/disable-usb-storage.conf"
    else
        log_message "Error: Failed to create USB storage blacklist file."
        exit 1
    fi

    # Unload usb-storage module if loaded
    if lsmod | grep -q usb_storage; then
        log_message "Unloading usb-storage module..."
        if modprobe -r usb-storage; then
            log_message "usb-storage module unloaded."
        else
            log_message "Warning: Failed to unload usb-storage module."
        fi
    else
        log_message "usb-storage module not loaded."
    fi

    # Update initramfs
    update_initramfs

    log_message "USB storage blocked. Reboot required to apply changes."
    echo "Run 'sudo reboot' to apply changes."
}

# Function to unblock USB storage
unblock_usb_storage() {
    log_message "Unblocking USB storage devices on $DISTRO..."

    # Remove blacklist file for usb-storage
    if [ -f /etc/modprobe.d/disable-usb-storage.conf ]; then
        rm /etc/modprobe.d/disable-usb-storage.conf
        if [ $? -eq 0 ]; then
            log_message "Removed /etc/modprobe.d/disable-usb-storage.conf"
        else
            log_message "Error: Failed to remove USB storage blacklist file."
            exit 1
        fi
    else
        log_message "USB storage blacklist file not found, nothing to remove."
    fi

    # Reload usb-storage module
    log_message "Reloading usb-storage module..."
    if modprobe usb-storage; then
        log_message "usb-storage module reloaded."
    else
        log_message "Warning: Failed to reload usb-storage module."
    fi

    # Update initramfs
    update_initramfs

    log_message "USB storage unblocked. Reboot required to apply changes."
    echo "Run 'sudo reboot' to apply changes."
}

# Function to block all USB devices (via usbhid and usbcore)
block_all_usb() {
    log_message "Blocking all USB devices on $DISTRO..."

    # Create blacklist file for usbhid and usbcore
    cat > /etc/modprobe.d/disable-all-usb.conf <<EOF
install usbhid /bin/true
install usbcore /bin/true
EOF
    if [ $? -eq 0 ]; then
        log_message "Created /etc/modprobe.d/disable-all-usb.conf"
    else
        log_message "Error: Failed to create all USB blacklist file."
        exit 1
    fi

    # Unload usbhid and usbcore modules if loaded
    for module in usbhid usbcore; do
        if lsmod | grep -q "$module"; then
            log_message "Unloading $module module..."
            if modprobe -r "$module"; then
                log_message "$module module unloaded."
            else
                log_message "Warning: Failed to unload $module module."
            fi
        else
            log_message "$module module not loaded."
        fi
    done

    # Update initramfs
    update_initramfs

    log_message "All USB devices blocked. Reboot required to apply changes."
    echo "Run 'sudo reboot' to apply changes."
}

# Function to unblock all USB devices
unblock_all_usb() {
    log_message "Unblocking all USB devices on $DISTRO..."

    # Remove blacklist file for all USB
    if [ -f /etc/modprobe.d/disable-all-usb.conf ]; then
        rm /etc/modprobe.d/disable-all-usb.conf
        if [ $? -eq 0 ]; then
            log_message "Removed /etc/modprobe.d/disable-all-usb.conf"
        else
            log_message "Error: Failed to remove all USB blacklist file."
            exit 1
        fi
    else
        log_message "All USB blacklist file not found, nothing to remove."
    fi

    # Reload usbhid and usbcore modules
    for module in usbcore usbhid; do
        log_message "Reloading $module module..."
        if modprobe "$module"; then
            log_message "$module module reloaded."
        else
            log_message "Warning: Failed to reload $module module."
        fi
    done

    # Update initramfs
    update_initramfs

    log_message "All USB devices unblocked. Reboot required to apply changes."
    echo "Run 'sudo reboot' to apply changes."
}

# Function to verify USB status
verify_status() {
    log_message "Verifying USB status on $DISTRO..."
    echo "USB Storage Status:"
    if lsmod | grep -q usb_storage; then
        log_message "USB storage is currently ENABLED (usb-storage module loaded)."
        echo "  USB storage: ENABLED"
    else
        log_message "USB storage is currently DISABLED (usb-storage module not loaded)."
        echo "  USB storage: DISABLED"
    fi
    echo "All USB Devices Status:"
    if lsmod | grep -q usbcore || lsmod | grep -q usbhid; then
        log_message "All USB devices are currently ENABLED (usbcore or usbhid module loaded)."
        echo "  All USB devices: ENABLED"
    else
        log_message "All USB devices are currently DISABLED (usbcore and usbhid modules not loaded)."
        echo "  All USB devices: DISABLED"
    fi
    echo "Check $LOG_FILE for details."
}

# Usage instructions
usage() {
    echo "Usage: $0 {block-storage|unblock-storage|block-all|unblock-all|status}"
    echo "  block-storage   - Block USB storage devices (e.g., flash drives, external HDDs)"
    echo "  unblock-storage - Unblock USB storage devices"
    echo "  block-all       - Block all USB devices (including keyboards, mice, etc.)"
    echo "  unblock-all     - Unblock all USB devices"
    echo "  status          - Check if USB storage or all USB devices are blocked"
    exit 1
}

# Detect distribution
detect_distro

# Main logic
case "$1" in
    block-storage)
        block_usb_storage
        ;;
    unblock-storage)
        unblock_usb_storage
        ;;
    block-all)
        block_all_usb
        ;;
    unblock-all)
        unblock_all_usb
        ;;
    status)
        verify_status
        ;;
    *)
        usage
        ;;
esac

exit 0
