package com.example.payment.health;
import com.example.payment.simulation.SimulationSettings;
import org.springframework.boot.actuate.health.Health;
import org.springframework.boot.actuate.health.HealthIndicator;
import org.springframework.stereotype.Component;
@Component("labReadiness")
public class ReadinessHealthIndicator implements HealthIndicator {
    private final SimulationSettings settings;
    public ReadinessHealthIndicator(SimulationSettings settings) { this.settings = settings; }
    @Override public Health health() { return settings.ready() ? Health.up().build() : Health.down().withDetail("simulation", "readiness disabled").build(); }
}
