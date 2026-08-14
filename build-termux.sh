pkg install taglib -y 
mkdir -p /data/data/com.termux/files/home/work
cd /data/data/com.termux/files/home/work
git clone https://github.com/taurusxin/ncmdump.git
cd ncmdump
cmake -DCMAKE_BUILD_TYPE=Release -B build
cmake --build build -j$(nproc)
cp /data/data/com.termux/files/home/work/ncmdump/build/ncmdump /data/data/com.termux/files/usr/bin/
rm -rf /data/data/com.termux/files/home/work/ncmdump
chmod +x /data/data/com.termux/files/home/work/ncmdump
/data/data/com.termux/files/home/work/ncmdump --help
