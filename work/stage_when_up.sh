#!/bin/bash
# Wait until the server answers SSH, then copy the two packages there and start a
# detached search for original U50LV platform files. Touches nothing on the card.
SSH="ssh -o BatchMode=yes -o ConnectTimeout=25"
for i in $(seq 1 120); do
  if timeout 45 $SSH server true 2>/dev/null; then
    timeout 400 rsync -a --timeout=120 -e "$SSH" /data4/ex-cc/alveoU50/packages/*.deb server:/data2/alveoU50/packages/ && echo "STAGED $(date +%T)"
    timeout 60 $SSH server 'cat > /data2/alveoU50/bin/find_u50lv.sh' <<'EOS'
#!/bin/bash
find /opt/xilinx /data2/Xilinx /home/binyu /var/cache/apt/archives /data2 -maxdepth 6 \( -path '*/alveoU50/*' -o -path '*/node_modules/*' \) -prune -o \( -iname '*u50lv*' -o -iname '*2902115*' \) -print > /data2/alveoU50/find_u50lv.txt 2>/dev/null
echo FIND_DONE >> /data2/alveoU50/find_u50lv.txt
EOS
    timeout 60 $SSH server 'chmod +x /data2/alveoU50/bin/find_u50lv.sh; tmux kill-session -t u50find 2>/dev/null; tmux new-session -d -s u50find /data2/alveoU50/bin/find_u50lv.sh; ls -la /data2/alveoU50/packages | tail -2 | cut -c24-130' && { echo "SEARCH_STARTED $(date +%T)"; exit 0; }
  fi
  sleep 240
done
echo "GAVE_UP $(date +%T)"; exit 1
