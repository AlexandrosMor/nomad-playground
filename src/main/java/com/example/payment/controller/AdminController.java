package com.example.payment.controller;
import com.example.payment.config.AppProperties;
import com.example.payment.simulation.SimulationSettings;
import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.validation.annotation.Validated;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;
@Profile("lab") @Validated @RestController @RequestMapping("/api/v1/admin")
public class AdminController {
    private final SimulationSettings settings; private final AppProperties defaults;
    public AdminController(SimulationSettings settings, AppProperties defaults) { this.settings = settings; this.defaults = defaults; }
    @PostMapping("/readiness/down") public void readyDown() { settings.ready(false); }
    @PostMapping("/readiness/up") public void readyUp() { settings.ready(true); }
    @PostMapping("/liveness/down") public void liveDown() { settings.live(false); }
    @PostMapping("/liveness/up") public void liveUp() { settings.live(true); }
    @PostMapping("/delay") public SettingsResult delay(@Valid @RequestBody DelayRequest request) { settings.delayMs(request.delayMs()); return result(); }
    @PostMapping("/error-rate") public SettingsResult rate(@Valid @RequestBody ErrorRateRequest request) { settings.errorRate(request.errorRate()); return result(); }
    @PostMapping("/reset") public SettingsResult reset() { settings.reset(defaults.paymentDelayMs(), defaults.paymentErrorRate()); return result(); }
    private SettingsResult result() { return new SettingsResult(settings.ready(), settings.live(), settings.delayMs(), settings.errorRate()); }
    public record SettingsResult(boolean ready, boolean live, long delayMs, double errorRate) { }
    public record DelayRequest(@NotNull @Min(0) @Max(30000) Long delayMs) { }
    public record ErrorRateRequest(@NotNull @DecimalMin("0.0") @DecimalMax("100.0") Double errorRate) { }
}
