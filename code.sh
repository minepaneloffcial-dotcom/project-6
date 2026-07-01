#!/bin/bash

# ==============================================================================
# PROXMOX VE ON VPS - PREMIUM 1-TAP INSTALLER
# Features: 
# - Error handling & logging
# - Tmux background execution (survives SSH disconnects)
# - KVM Acceleration auto-detection (Massive speed boost if supported)
# - Interactive Menu
# ==============================================================================

# Colors for terminal output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Variables (Easily editable)
ISO_URL="https://downloads.proxmox.com/iso/proxmox-ve_8.2-1.iso"
ISO_FILE="proxmox.iso"
DISK_FILE="proxmox.qcow2"
DISK_SIZE="60G"
RAM_SIZE="4096"
INSTALL_RAM="8192"
CPU_CORES="4"
SSH_PORT="2022"
WEB_PORT="8006"
NOVNC_PORT="6080"
VNC_DISPLAY=":0"
VNC_PORT_INTERNAL="5900"
TMUX_SESSION="proxmox_vm"
TMUX_NOVNC="proxmox_novnc"

# Print Banner
print_banner() {
    echo -e "${CYAN}"
    echo "===================================================="
    echo "      PROXMOX VE VPS INSTALLER (PREMIUM EDITION)    "
    echo "===================================================="
    echo -e "${NC}"
}

# Check if running as root
check_root() {
    if [ "$EUID" -ne 0 ]; then
        echo -e "${RED}[-] Please run this script as root!${NC}"
        exit 1
    fi
}

# Install dependencies
install_dependencies() {
    echo -e "${YELLOW}[*] Updating system and installing dependencies...${NC}"
    apt update && apt upgrade -y > /dev/null 2>&1
    apt install -y qemu-system-x86 qemu-utils wget novnc websockify tmux > /dev/null 2>&1
    if [ $? -eq 0 ]; then
        echo -e "${GREEN}[+] Dependencies installed successfully.${NC}"
    else
        echo -e "${RED}[-] Failed to install dependencies. Check your internet connection.${NC}"
        exit 1
    fi
}

# Download Proxmox ISO
download_iso() {
    if [ -f "$ISO_FILE" ]; then
        echo -e "${YELLOW}[*] ISO file already exists. Skipping download.${NC}"
    else
        echo -e "${YELLOW}[*] Downloading Proxmox VE ISO (This may take a few minutes)...${NC}"
        wget -q --show-progress -O "$ISO_FILE" "$ISO_URL"
        if [ $? -ne 0 ]; then
            echo -e "${RED}[-] Failed to download Proxmox ISO.${NC}"
            exit 1
        fi
        echo -e "${GREEN}[+] ISO downloaded successfully.${NC}"
    fi
}

# Create Virtual Disk
create_disk() {
    if [ -f "$DISK_FILE" ]; then
        echo -e "${YELLOW}[*] Virtual disk already exists. Skipping creation.${NC}"
    else
        echo -e "${YELLOW}[*] Creating $DISK_SIZE virtual disk...${NC}"
        qemu-img create -f qcow2 "$DISK_FILE" "$DISK_SIZE" > /dev/null 2>&1
        echo -e "${GREEN}[+] Virtual disk created.${NC}"
    fi
}

# Start noVNC Web Access
start_novnc() {
    # Kill existing websockify if running
    pkill -f "websockify.*$NOVNC_PORT" > /dev/null 2>&1
    
    echo -e "${YELLOW}[*] Starting noVNC Web Server on port $NOVNC_PORT...${NC}"
    tmux kill-session -t $TMUX_NOVNC 2>/dev/null
    tmux new-session -d -s $TMUX_NOVNC "websockify --web=/usr/share/novnc/ $NOVNC_PORT localhost:$VNC_PORT_INTERNAL"
    
    # Get Public IP
    PUBLIC_IP=$(curl -s http://checkip.amazonaws.com || echo "YOUR_SERVER_IP")
    
    echo -e "${GREEN}[+] noVNC Started successfully!${NC}"
    echo -e "${CYAN}====================================================${NC}"
    echo -e "${GREEN}Access your VM via Browser:${NC} http://$PUBLIC_IP:$NOVNC_PORT/vnc.html"
    echo -e "${CYAN}====================================================${NC}"
}

# Check for KVM Support (Hardware Acceleration)
check_kvm() {
    if [ -e /dev/kvm ]; then
        echo -e "${GREEN}[+] KVM Acceleration Available! Using it for maximum performance.${NC}"
        ACCEL="-enable-kvm -cpu host"
    else
        echo -e "${YELLOW}[!] KVM not available. Falling back to TCG (Software Emulation). VM will be slower.${NC}"
        ACCEL="-accel tcg -cpu qemu64"
    fi
}

# Start VM (Installation Mode)
start_install_vm() {
    echo -e "${YELLOW}[*] Starting Proxmox VM in Installation Mode...${NC}"
    check_kvm
    
    # Stop existing VM if running
    stop_vm_silent
    
    tmux new-session -d -s $TMUX_SESSION "qemu-system-x86_64 \
      -machine pc \
      $ACCEL \
      -m $INSTALL_RAM \
      -smp $CPU_CORES \
      -drive file=$DISK_FILE,format=qcow2 \
      -cdrom $ISO_FILE \
      -boot d \
      -net nic -net user,hostfwd=tcp::$SSH_PORT-:22,hostfwd=tcp::$WEB_PORT-:8006 \
      -vnc $VNC_DISPLAY"
    
    start_novnc
    echo -e "${GREEN}[+] VM is running in the background. Complete the installation via the Web UI.${NC}"
}

# Start VM (Normal Mode - After Installation)
start_normal_vm() {
    if [ ! -f "$DISK_FILE" ]; then
        echo -e "${RED}[-] No virtual disk found. Please run the installation first.${NC}"
        return
    fi
    
    echo -e "${YELLOW}[*] Starting Proxmox VM in Normal Mode...${NC}"
    check_kvm
    
    # Stop existing VM if running
    stop_vm_silent
    
    tmux new-session -d -s $TMUX_SESSION "qemu-system-x86_64 \
      -machine pc \
      $ACCEL \
      -m $RAM_SIZE \
      -smp $CPU_CORES \
      -drive file=$DISK_FILE,format=qcow2 \
      -boot c \
      -net nic -net user,hostfwd=tcp::$SSH_PORT-:22,hostfwd=tcp::$WEB_PORT-:8006 \
      -vnc $VNC_DISPLAY"
    
    start_novnc
    echo -e "${GREEN}[+] VM is running in the background.${NC}"
}

# Stop VM
stop_vm() {
    echo -e "${YELLOW}[*] Stopping VM and noVNC...${NC}"
    tmux kill-session -t $TMUX_SESSION 2>/dev/null
    tmux kill-session -t $TMUX_NOVNC 2>/dev/null
    echo -e "${GREEN}[+] VM and noVNC stopped.${NC}"
}

stop_vm_silent() {
    tmux kill-session -t $TMUX_SESSION 2>/dev/null
    tmux kill-session -t $TMUX_NOVNC 2>/dev/null
}

# Show Status
show_status() {
    echo -e "${CYAN}--- VM Status ---${NC}"
    if tmux has-session -t $TMUX_SESSION 2>/dev/null; then
        echo -e "VM State: ${GREEN}Running${NC}"
    else
        echo -e "VM State: ${RED}Stopped${NC}"
    fi
    
    echo -e "\n${CYAN}--- Port Forwarding ---${NC}"
    echo -e "Proxmox Web UI (Inside VM): ${YELLOW}http://localhost:$WEB_PORT${NC}"
    echo -e "SSH (Inside VM): ${YELLOW}localhost:$SSH_PORT${NC}"
    echo -e "noVNC Browser Access: ${YELLOW}http://localhost:$NOVNC_PORT/vnc.html${NC}"
}

# Main Menu
main_menu() {
    while true; do
        echo ""
        echo -e "${BLUE}Choose an option:${NC}"
        echo "1) Fresh Install (Download ISO, Create Disk, Boot Installer)"
        echo "2) Boot Installed Proxmox (Normal Mode)"
        echo "3) Stop VM & noVNC"
        echo "4) Check Status & Ports"
        echo "5) Exit"
        read -p "Enter choice [1-5]: " choice
        
        case $choice in
            1) install_dependencies; download_iso; create_disk; start_install_vm;;
            2) start_normal_vm;;
            3) stop_vm;;
            4) show_status;;
            5) exit 0;;
            *) echo -e "${RED}Invalid option. Try again.${NC}";;
        esac
    done
}

# Execute Script
print_banner
check_root
main_menu
