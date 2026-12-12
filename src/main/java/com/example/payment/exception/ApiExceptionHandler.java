package com.example.payment.exception;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import jakarta.validation.ConstraintViolationException;
import java.time.Instant;
import java.util.Map;
@RestControllerAdvice
public class ApiExceptionHandler {
    @ExceptionHandler(MethodArgumentNotValidException.class) public ResponseEntity<?> invalid(MethodArgumentNotValidException e) { return ResponseEntity.badRequest().body(Map.of("timestamp", Instant.now(), "status", 400, "error", "Invalid request", "message", e.getBindingResult().getFieldErrors().stream().map(x -> x.getField()+": "+x.getDefaultMessage()).toList())); }
    @ExceptionHandler(ConstraintViolationException.class) public ResponseEntity<?> constraint(ConstraintViolationException e) { return ResponseEntity.badRequest().body(Map.of("timestamp", Instant.now(), "status", 400, "error", "Invalid request", "message", e.getMessage())); }
}
