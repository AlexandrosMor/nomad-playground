package com.example.payment.controller;
import com.example.payment.dto.PaymentRequest;
import com.example.payment.model.Payment;
import com.example.payment.repository.PaymentRepository;
import com.example.payment.service.PaymentService;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;
import java.util.List;
import java.util.UUID;
@RestController @RequestMapping("/api/v1/payments")
public class PaymentController {
    private final PaymentService service; private final PaymentRepository repository;
    public PaymentController(PaymentService service, PaymentRepository repository) { this.service = service; this.repository = repository; }
    @PostMapping @ResponseStatus(HttpStatus.CREATED) public Payment create(@Valid @RequestBody PaymentRequest request) { return service.create(request); }
    @GetMapping("/{id}") public Payment get(@PathVariable UUID id) { return repository.find(id).orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Payment not found")); }
    @GetMapping public List<Payment> list() { return repository.all(); }
}
