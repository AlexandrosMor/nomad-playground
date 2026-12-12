package com.example.payment.simulation;
import org.springframework.stereotype.Component;
import org.springframework.context.annotation.Profile;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;
@Component
@Profile("lab")
public class SimulationSettings {
    private final AtomicBoolean ready = new AtomicBoolean(true), live = new AtomicBoolean(true);
    private final AtomicLong delayMs = new AtomicLong();
    private final AtomicReference<Double> errorRate = new AtomicReference<>(0.0);
    public boolean ready() { return ready.get(); } public boolean live() { return live.get(); }
    public void ready(boolean value) { ready.set(value); } public void live(boolean value) { live.set(value); }
    public long delayMs() { return delayMs.get(); } public void delayMs(long value) { delayMs.set(value); }
    public double errorRate() { return errorRate.get(); } public void errorRate(double value) { errorRate.set(value); }
    public void reset(long delay, double rate) { ready.set(true); live.set(true); delayMs.set(delay); errorRate.set(rate); }
}
