## Install theme first

```
sudo add-apt-repository ppa:danielrichter2007/grub-customizer
```
```
sudo apt update
```
```
sudo apt install grub-customizer
```
```
sudo grub-customizer
```
```
ls /etc/grub.d/ | grep memtest
```

omkar@altair-dec-2026:~$ ls /etc/grub.d/ | grep memtest
20_memtest86+_proxy

```
sudo chmod -x /etc/grub.d/20_memtest86+_proxy
```
```
sudo update-grub
```