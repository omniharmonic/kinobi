#!/bin/bash

# Kinobi Keeper - Production Server Guardian
# Ensures Kinobi stays running reliably on port 3000

KINOBI_PORT=3000
HEALTH_CHECK_INTERVAL=60  # Check health every minute
MAX_CONSECUTIVE_FAILURES=3
RESTART_DELAY=5

echo "🎯 Kinobi Keeper - Production Server Guardian"
echo "=============================================="
echo "Port: $KINOBI_PORT"
echo "Health check interval: ${HEALTH_CHECK_INTERVAL}s"
echo "Max failures before restart: $MAX_CONSECUTIVE_FAILURES"
echo ""

# Function to check if Kinobi is running and healthy
check_kinobi_health() {
    # Check if port is responding
    if ! curl -f -s http://localhost:$KINOBI_PORT >/dev/null 2>&1; then
        return 1
    fi
    
    # Check if API is responding
    if ! curl -f -s http://localhost:$KINOBI_PORT/api/app-version >/dev/null 2>&1; then
        return 1
    fi
    
    return 0
}

# Function to kill any process using our port
kill_port_processes() {
    echo "[$(date)] 🔧 Clearing port $KINOBI_PORT..."
    lsof -ti:$KINOBI_PORT | xargs kill -9 2>/dev/null || true
    sleep 2
}

# Function to start Kinobi
start_kinobi() {
    echo "[$(date)] 🚀 Starting Kinobi..."
    
    # Ensure port is clear
    kill_port_processes
    
    # Start Kinobi in background
    nohup bun run start > kinobi.log 2>&1 &
    KINOBI_PID=$!
    
    echo "[$(date)] 📝 Kinobi started with PID: $KINOBI_PID"
    echo $KINOBI_PID > kinobi.pid
    
    # Wait a moment for startup
    sleep 5
    
    # Check if it started successfully
    if check_kinobi_health; then
        echo "[$(date)] ✅ Kinobi is running and healthy!"
        return 0
    else
        echo "[$(date)] ❌ Kinobi failed to start properly"
        return 1
    fi
}

# Function to stop Kinobi gracefully
stop_kinobi() {
    if [ -f kinobi.pid ]; then
        PID=$(cat kinobi.pid)
        echo "[$(date)] 🛑 Stopping Kinobi (PID: $PID)..."
        kill -TERM $PID 2>/dev/null || true
        sleep 3
        kill -9 $PID 2>/dev/null || true
        rm -f kinobi.pid
    fi
    kill_port_processes
}

# Trap exit signals for graceful shutdown
trap 'echo "[$(date)] 🛑 Kinobi Keeper shutting down..."; stop_kinobi; exit 0' INT TERM

# Main keeper loop
consecutive_failures=0

# Initial startup
echo "[$(date)] 🎯 Starting initial Kinobi instance..."
if ! start_kinobi; then
    echo "[$(date)] ❌ Failed to start Kinobi initially. Exiting."
    exit 1
fi

echo "[$(date)] 👀 Starting health monitoring..."
echo ""

# Main monitoring loop
while true; do
    sleep $HEALTH_CHECK_INTERVAL
    
    if check_kinobi_health; then
        # Kinobi is healthy
        if [ $consecutive_failures -gt 0 ]; then
            echo "[$(date)] ✅ Kinobi recovered! Resetting failure counter."
            consecutive_failures=0
        else
            echo "[$(date)] 💚 Kinobi healthy (port $KINOBI_PORT)"
        fi
    else
        # Kinobi is not healthy
        consecutive_failures=$((consecutive_failures + 1))
        echo "[$(date)] ⚠️  Kinobi health check failed ($consecutive_failures/$MAX_CONSECUTIVE_FAILURES)"
        
        if [ $consecutive_failures -ge $MAX_CONSECUTIVE_FAILURES ]; then
            echo "[$(date)] 🔄 Maximum failures reached. Restarting Kinobi..."
            
            stop_kinobi
            sleep $RESTART_DELAY
            
            if start_kinobi; then
                consecutive_failures=0
                echo "[$(date)] ✅ Kinobi successfully restarted!"
            else
                echo "[$(date)] ❌ Failed to restart Kinobi. Will try again..."
                sleep $RESTART_DELAY
            fi
        fi
    fi
done 