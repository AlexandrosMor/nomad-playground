package com.example.payment.config;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.validation.annotation.Validated;

@Validated
@ConfigurationProperties("app")
public record AppProperties(@NotBlank String version, @NotBlank String instanceId,
        @Min(0) @Max(30000) long paymentDelayMs, @DecimalMin("0.0") @DecimalMax("100.0") double paymentErrorRate) { }
