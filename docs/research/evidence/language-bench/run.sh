cd work/langbench
swiftc -O -parse-as-library a.swift -o swift && swiftc -O -parse-as-library -D UI a.swift -o swift-ui || exit 1
stat -f '%N %z' blood-0 blood-1 rust rust-ui cpp cpp-ui swift swift-ui
for r in 1 2 3 4 5; do for b in blood-0 rust cpp swift blood-1 rust-ui cpp-ui swift-ui; do
 ./$b & p=$!; sleep 1.5
 f=$(footprint -p $p 2>/dev/null | grep -m1 -i 'footprint:'); echo "$r $b rss=$(ps -o rss= -p $p) cpu=$(ps -o time= -p $p) $f"
 kill $p; wait $p 2>/dev/null; done; done
footprint -p AeroSpace | grep -i footprint | head -3
echo END
