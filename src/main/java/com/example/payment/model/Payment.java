package com.example.payment.model;
import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;
public record Payment(UUID paymentId, String merchantId, BigDecimal amount, String currency, PaymentMethod paymentMethod, PaymentStatus status, String instanceId, String version, Instant createdAt) { }
