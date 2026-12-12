package com.example.payment.health;
import com.example.payment.simulation.SimulationSettings;
import org.springframework.boot.actuate.health.Health;
import org.springframework.boot.actuate.health.HealthIndicator;
import org.springframework.stereotype.Component;
@Component("labSimulation")
public class SimulationHealthIndicator implements HealthIndicator {
    private final SimulationSettings settings;
    public SimulationHealthIndicator(SimulationSettings settings) { this.settings = settings; }
    @Override public Health health() { return settings.live() ? Health.up().build() : Health.down().withDetail("simulation", "liveness disabled").build(); }
}
