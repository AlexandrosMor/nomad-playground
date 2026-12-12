package com.example.payment.simulation;

import org.springframework.context.annotation.Profile;
import org.springframework.stereotype.Component;

/** Fixed healthy/no-fault settings outside the explicitly enabled lab profile. */
@Component
@Profile("!lab")
public class DisabledSimulationSettings extends SimulationSettings {
    @Override public boolean ready() { return true; }
    @Override public boolean live() { return true; }
    @Override public void ready(boolean value) { }
    @Override public void live(boolean value) { }
    @Override public long delayMs() { return 0; }
    @Override public void delayMs(long value) { }
    @Override public double errorRate() { return 0; }
    @Override public void errorRate(double value) { }
    @Override public void reset(long delay, double rate) { }
}
