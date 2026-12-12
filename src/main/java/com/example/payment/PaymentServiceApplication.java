package com.example.payment;

import com.example.payment.config.AppProperties;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.boot.context.event.ApplicationFailedEvent;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.event.EventListener;
import org.springframework.context.event.ContextClosedEvent;

@SpringBootApplication
@EnableConfigurationProperties(AppProperties.class)
public class PaymentServiceApplication {
    private static final Logger log = LoggerFactory.getLogger(PaymentServiceApplication.class);
    public static void main(String[] args) { SpringApplication.run(PaymentServiceApplication.class, args); }
    @EventListener public void ready(ApplicationReadyEvent event) { log.info("payment-service started instanceId={}", event.getApplicationContext().getEnvironment().getProperty("app.instance-id")); }
    @EventListener public void closing(ContextClosedEvent event) { log.info("payment-service shutting down gracefully"); }
    @EventListener public void failed(ApplicationFailedEvent event) { log.error("payment-service startup failed", event.getException()); }
}
