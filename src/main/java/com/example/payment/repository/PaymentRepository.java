package com.example.payment.repository;
import com.example.payment.model.Payment;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import org.springframework.stereotype.Repository;
@Repository
public class PaymentRepository {
    private final Map<UUID, Payment> payments = new ConcurrentHashMap<>();
    public Payment save(Payment payment) { payments.put(payment.paymentId(), payment); return payment; }
    public Optional<Payment> find(UUID id) { return Optional.ofNullable(payments.get(id)); }
    public List<Payment> all() { return payments.values().stream().sorted(Comparator.comparing(Payment::createdAt).reversed()).toList(); }
}
