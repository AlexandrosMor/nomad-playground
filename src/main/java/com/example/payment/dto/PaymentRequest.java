package com.example.payment.dto;
import com.example.payment.model.PaymentMethod;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.math.BigDecimal;
public record PaymentRequest(@NotBlank @Size(max=100) String merchantId, @NotNull @DecimalMin(value="0.01") @Digits(integer=12,fraction=2) BigDecimal amount, @NotBlank @Pattern(regexp="[A-Z]{3}") String currency, @NotNull PaymentMethod paymentMethod) { }
