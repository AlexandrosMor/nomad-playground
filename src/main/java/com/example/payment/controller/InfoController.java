package com.example.payment.controller;
import com.example.payment.config.AppProperties;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;
import java.lang.management.ManagementFactory;
import java.time.Instant;
@RestController
public class InfoController {
    private final AppProperties properties; private final Instant startedAt = Instant.now(); private final long startNanos = System.nanoTime();
    public InfoController(AppProperties properties) { this.properties = properties; }
    @GetMapping("/api/v1/info") public Info info() { return new Info("payment-service", properties.instanceId(), System.getenv().getOrDefault("HOSTNAME", "unknown"), properties.version(), (System.nanoTime()-startNanos)/1_000_000_000, startedAt); }
    public record Info(String application, String instanceId, String hostname, String version, long uptimeSeconds, Instant startedAt) { }
}
