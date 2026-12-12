package com.example.payment.service;

import com.example.payment.config.AppProperties;
import com.example.payment.dto.PaymentRequest;
import com.example.payment.model.Payment;
import com.example.payment.model.PaymentStatus;
import com.example.payment.repository.PaymentRepository;
import com.example.payment.simulation.SimulationSettings;
import io.micrometer.core.instrument.MeterRegistry;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import java.time.Instant;
import java.util.UUID;

@Service
public class PaymentService {
    private static final Logger log = LoggerFactory.getLogger(PaymentService.class);
    private final PaymentRepository repository; private final SimulationSettings settings; private final AppProperties properties;
    private final MeterRegistry metrics;
    public PaymentService(PaymentRepository repository, SimulationSettings settings, AppProperties properties, MeterRegistry metrics) {
        this.repository = repository; this.settings = settings; this.properties = properties; this.metrics = metrics;
    }
    public Payment create(PaymentRequest request) {
        long start = System.nanoTime(); PaymentStatus status;
        try {
            long delay = settings.delayMs(); if (delay > 0) Thread.sleep(delay);
            status = Math.random() * 100 < settings.errorRate() ? PaymentStatus.ERROR : PaymentStatus.AUTHORIZED;
            Payment payment = new Payment(UUID.randomUUID(), request.merchantId(), request.amount(), request.currency(), request.paymentMethod(), status, properties.instanceId(), properties.version(), Instant.now());
            repository.save(payment);
            metrics.counter("payments.processed", "status", status.name().toLowerCase()).increment();
            log.info("payment processed instanceId={} paymentId={} status={}", properties.instanceId(), payment.paymentId(), status);
            return payment;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt(); throw new IllegalStateException("Payment processing interrupted", e);
        } finally { metrics.timer("payments.processing.duration").record(System.nanoTime() - start, java.util.concurrent.TimeUnit.NANOSECONDS); }
    }
}
