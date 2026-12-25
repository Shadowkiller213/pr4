#!/usr/bin/env bash
set -u

export RMW_IMPLEMENTATION=rmw_fastrtps_cpp
export ROS_DOMAIN_ID=44
export ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST
export GZ_PARTITION=pr4

source /opt/ros/jazzy/setup.bash
source "$HOME/ros2_ws_p4/install/setup.bash"

LAUNCH_PID=""
BAG_PID=""
CLIENT1_PID=""

kill_sim() {
    if [ -n "$BAG_PID" ] && kill -0 "$BAG_PID" 2>/dev/null; then
        kill -INT "$BAG_PID" 2>/dev/null || true
        wait "$BAG_PID" 2>/dev/null || true
    fi
    BAG_PID=""
    if [ -n "$CLIENT1_PID" ] && kill -0 "$CLIENT1_PID" 2>/dev/null; then
        kill -TERM "$CLIENT1_PID" 2>/dev/null || true
        wait "$CLIENT1_PID" 2>/dev/null || true
    fi
    CLIENT1_PID=""
    if [ -n "$LAUNCH_PID" ] && kill -0 "$LAUNCH_PID" 2>/dev/null; then
        kill -INT "$LAUNCH_PID" 2>/dev/null || true
        sleep 1
        kill -TERM "$LAUNCH_PID" 2>/dev/null || true
        wait "$LAUNCH_PID" 2>/dev/null || true
    fi
    LAUNCH_PID=""
    pkill -9 -f 'gz sim' 2>/dev/null || true
    pkill -9 -f 'ruby.*gz' 2>/dev/null || true
    pkill -9 -f 'motion_controller' 2>/dev/null || true
    pkill -9 -f 'parameter_bridge' 2>/dev/null || true
    pkill -9 -f 'robot_state_publisher' 2>/dev/null || true
    pkill -9 -f 'drive_distance_client' 2>/dev/null || true
    pkill -9 -f 'scan_monitor' 2>/dev/null || true
    sleep 1
}

cleanup() {
    echo ""
    echo "[INFO] Завершение всех процессов ROS 2 и Gazebo Harmonic..."
    kill_sim
    echo "[INFO] Очистка завершена."
}

trap cleanup EXIT INT TERM

wait_for_stack() {
    echo "[INFO] Ожидание готовности /odom, /scan и сервиса /stop..."
    local tries=0
    while [ "$tries" -lt 45 ]; do
        if ros2 topic list 2>/dev/null | grep -qx '/odom' \
           && ros2 topic list 2>/dev/null | grep -qx '/scan' \
           && ros2 service list 2>/dev/null | grep -qx '/stop'; then
            echo "[OK] Стек готов."
            return 0
        fi
        sleep 1
        tries=$((tries + 1))
    done
    echo "[WARN] Тайм-аут ожидания стека — продолжаю выполнение."
    return 0
}

echo "===================================================================="
echo "  ДЕМОНСТРАЦИЯ ПРАКТИЧЕСКОЙ РАБОТЫ № 4"
echo "  Управление роботом и итоговые испытания (ROS 2 Jazzy + Gazebo 8)"
echo "===================================================================="

# ------------------------------------------------------------------
# ЭТАП 0: Модульные тесты pytest
# ------------------------------------------------------------------
echo ""
echo "--- [ЭТАП 0] Модульные тесты pytest ---"
pytest -v "$HOME/ros2_ws_p4/src/ros2_book_robot/test/test_control.py" \
          "$HOME/ros2_ws_p4/src/ros2_book_robot/test/test_practical_sector.py"

# ------------------------------------------------------------------
# ЭТАП 1: Работа 4.1 — Ручной режим + Gazebo Harmonic GUI
# ------------------------------------------------------------------
echo ""
echo "--- [ЭТАП 1] Работа 4.1: Ручной режим и Gazebo Harmonic (GUI) ---"
kill_sim
ros2 launch ros2_book_robot robot.launch.py backend:=sim gui:=true control_mode:=manual \
    >/tmp/demo_pr4_launch_manual.log 2>&1 &
LAUNCH_PID=$!
wait_for_stack
sleep 2

echo "[1.1] Подача ручной команды: linear.x = 0.10 м/с (2 с)..."
timeout 2s ros2 topic pub -r 10 /cmd_vel_manual geometry_msgs/msg/Twist \
    '{linear: {x: 0.10}, angular: {z: 0.0}}' >/dev/null 2>&1 || true

echo "[1.2] Проверка автоматической остановки по тайм-ауту manual_timeout_s=0.50 с..."
sleep 1
timeout 1.5s ros2 topic echo --once /cmd_vel 2>/dev/null | head -n 12 || true

echo "[1.3] Вызов сервиса /stop..."
ros2 service call /stop std_srvs/srv/Trigger '{}' || true

echo "[1.4] Проверка ограничения max_linear_mps:=0.05 (отправляем 0.12 м/с)..."
ros2 param set /motion_controller max_linear_mps 0.05 || true
timeout 1.5s ros2 topic pub -r 10 /cmd_vel_manual geometry_msgs/msg/Twist \
    '{linear: {x: 0.12}, angular: {z: 0.0}}' >/dev/null 2>&1 &
sleep 0.6
timeout 1.5s ros2 topic echo --once /cmd_vel 2>/dev/null | head -n 10 || true
wait 2>/dev/null || true

echo "[1.5] Восстановление max_linear_mps=0.15 и поворот angular.z = +0.20 рад/с (1.5 с)..."
ros2 param set /motion_controller max_linear_mps 0.15 || true
timeout 1.5s ros2 topic pub -r 10 /cmd_vel_manual geometry_msgs/msg/Twist \
    '{linear: {x: 0.0}, angular: {z: 0.20}}' >/dev/null 2>&1 || true
ros2 service call /stop std_srvs/srv/Trigger '{}' >/dev/null 2>&1 || true

# ------------------------------------------------------------------
# Перезапуск чистого мира в режиме auto (GUI)
# ------------------------------------------------------------------
echo ""
echo "[INFO] Перезапуск чистого мира Gazebo Harmonic в режиме control_mode:=auto..."
kill_sim
ros2 launch ros2_book_robot robot.launch.py backend:=sim gui:=true control_mode:=auto \
    >/tmp/demo_pr4_launch_auto.log 2>&1 &
LAUNCH_PID=$!
wait_for_stack
sleep 2

# ------------------------------------------------------------------
# ЭТАП 2: Работа 4.2 — Лидар, одометрия и проезд 0.30 м + запись MCAP
# ------------------------------------------------------------------
echo ""
echo "--- [ЭТАП 2] Работа 4.2: Лидар, проезд 0.30 м и запись MCAP (4.4) ---"
echo "[2.1] Показания scan_monitor (2 с):"
timeout 2s ros2 run ros2_book_robot scan_monitor || true

echo "[2.2] Запись MCAP в /tmp/demo_p4_straight и проезд 0.30 м со скоростью 0.10 м/с..."
rm -rf /tmp/demo_p4_straight
ros2 bag record -s mcap -o /tmp/demo_p4_straight \
    /clock /odom /scan /cmd_vel /tf /tf_static >/tmp/demo_pr4_bag.log 2>&1 &
BAG_PID=$!
sleep 1

ros2 run ros2_book_robot drive_distance_client --ros-args \
    -p distance_m:=0.30 -p speed_mps:=0.10 || true

sleep 1
if [ -n "$BAG_PID" ] && kill -0 "$BAG_PID" 2>/dev/null; then
    kill -INT "$BAG_PID" 2>/dev/null || true
    wait "$BAG_PID" 2>/dev/null || true
fi
BAG_PID=""

echo "[2.3] Сводка записанного bag-файла:"
ros2 bag info /tmp/demo_p4_straight || true

echo "[2.4] Параметры /motion_controller:"
ros2 param dump /motion_controller || true

# ------------------------------------------------------------------
# ЭТАП 3: Работа 4.3 — Сценарии отмены и отказов (Б, А, Г, В)
# ------------------------------------------------------------------
echo ""
echo "--- [ЭТАП 3] Работа 4.3: Сценарии отмены и отказов ---"

echo "[Опыт Б] Некорректная цель distance_m:=2.10 (ожидается REJECTED):"
ros2 run ros2_book_robot drive_distance_client --ros-args \
    -p distance_m:=2.10 -p speed_mps:=0.10 || true

echo ""
echo "[Опыт А] Отмена цели distance_m:=0.50 через cancel_after_s:=1.0 (ожидается CANCELED):"
ros2 run ros2_book_robot drive_distance_client --ros-args \
    -p distance_m:=0.50 -p speed_mps:=0.10 -p cancel_after_s:=1.0 || true

echo ""
echo "[Опыт Г] Конкуренция двух клиентов:"
ros2 run ros2_book_robot drive_distance_client --ros-args \
    -p distance_m:=0.40 -p speed_mps:=0.10 >/tmp/demo_pr4_c1.log 2>&1 &
CLIENT1_PID=$!
sleep 0.5
ros2 run ros2_book_robot drive_distance_client --ros-args \
    -p distance_m:=0.20 -p speed_mps:=0.10 || true
wait "$CLIENT1_PID" 2>/dev/null || true
CLIENT1_PID=""
cat /tmp/demo_pr4_c1.log 2>/dev/null || true

echo ""
echo "[Опыт В] Движение к препятствию distance_m:=1.20 (ожидается ABORTED на 0.35 м):"
ros2 run ros2_book_robot drive_distance_client --ros-args \
    -p distance_m:=1.20 -p speed_mps:=0.10 || true

echo ""
echo "===================================================================="
echo "  Демонстрация ПР № 4 завершена!"
echo "  Gazebo Harmonic открыт для осмотра."
echo "  Нажмите Enter для закрытия симулятора..."
echo "===================================================================="
read -r
