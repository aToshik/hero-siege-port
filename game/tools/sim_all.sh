#!/bin/sh
# Прогон бота за всех Смотрителей параллельно: sh tools/sim_all.sh [прогонов на героя] [godot] [доп. аргументы, напр. --tune=hero.regen=2]
# Запускать из папки game/. Печатает строки RESULT. Только часть героев: HEROES="gunner mistblade" sh tools/sim_all.sh 3 godot
N=${1:-2}
GODOT=${2:-godot}
shift 2 2>/dev/null
OUT=$(mktemp -d)
for h in ${HEROES:-signal smith weaver bellringer harpooner ashbearer mistblade houndmaster gunner stormcaller lightbearer sapper}; do
  i=0
  while [ $i -lt $N ]; do
    "$GODOT" --headless --fixed-fps 30 -s res://tools/sim.gd -- --flat --quiet --hero=$h "$@" > "$OUT/$h.$i.txt" 2>&1 &
    i=$((i+1))
  done
done
wait
grep -h RESULT "$OUT"/*.txt | sort
rm -rf "$OUT"
