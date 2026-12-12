package com.example.payment;

import com.example.payment.dto.PaymentRequest;
import com.example.payment.model.PaymentMethod;
import com.example.payment.model.PaymentStatus;
import com.example.payment.repository.PaymentRepository;
import com.example.payment.simulation.SimulationSettings;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import java.math.BigDecimal;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest @AutoConfigureMockMvc @ActiveProfiles("lab")
class PaymentServiceApplicationTests {
    @Autowired MockMvc mvc; @Autowired ObjectMapper mapper; @Autowired PaymentRepository repository; @Autowired SimulationSettings settings;
    @Test void createsAndRetrievesPayment() throws Exception {
        String response = mvc.perform(post("/api/v1/payments").contentType(MediaType.APPLICATION_JSON).content(mapper.writeValueAsString(new PaymentRequest("merchant-1", new BigDecimal("10.50"), "EUR", PaymentMethod.BANCONTACT))))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.status").value("AUTHORIZED")).andExpect(jsonPath("$.instanceId").exists()).andReturn().getResponse().getContentAsString();
        String id = mapper.readTree(response).get("paymentId").asText();
        mvc.perform(get("/api/v1/payments/" + id)).andExpect(status().isOk()).andExpect(jsonPath("$.paymentId").value(id));
        mvc.perform(get("/api/v1/payments")).andExpect(status().isOk()).andExpect(jsonPath("$[0].paymentId").value(id));
    }
    @Test void rejectsInvalidAndUnknownPayments() throws Exception {
        mvc.perform(post("/api/v1/payments").contentType(MediaType.APPLICATION_JSON).content("{}" )).andExpect(status().isBadRequest());
        mvc.perform(get("/api/v1/payments/00000000-0000-0000-0000-000000000001")).andExpect(status().isNotFound());
    }
    @Test void failureAndDelayCanBeConfiguredInLab() throws Exception {
        mvc.perform(post("/api/v1/admin/error-rate").contentType(MediaType.APPLICATION_JSON).content("{\"errorRate\":100}" )).andExpect(status().isOk());
        String body = mvc.perform(post("/api/v1/payments").contentType(MediaType.APPLICATION_JSON).content(mapper.writeValueAsString(new PaymentRequest("merchant-2", new BigDecimal("2.00"), "EUR", PaymentMethod.VISA))))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        assertThat(mapper.readTree(body).get("status").asText()).isEqualTo(PaymentStatus.ERROR.name());
        mvc.perform(post("/api/v1/admin/delay").contentType(MediaType.APPLICATION_JSON).content("{\"delayMs\":60}" )).andExpect(status().isOk());
        long start = System.nanoTime();
        mvc.perform(post("/api/v1/payments").contentType(MediaType.APPLICATION_JSON).content(mapper.writeValueAsString(new PaymentRequest("merchant-3", new BigDecimal("3.00"), "EUR", PaymentMethod.VISA))))
                .andExpect(status().isCreated());
        assertThat((System.nanoTime() - start) / 1_000_000).isGreaterThanOrEqualTo(50);
        mvc.perform(post("/api/v1/admin/delay").contentType(MediaType.APPLICATION_JSON).content("{\"delayMs\":30100}" )).andExpect(status().isBadRequest());
        mvc.perform(post("/api/v1/admin/reset")).andExpect(status().isOk());
    }
    @Test void healthTransitionsAndInstanceInfo() throws Exception {
        mvc.perform(get("/api/v1/info")).andExpect(status().isOk()).andExpect(jsonPath("$.application").value("payment-service")).andExpect(jsonPath("$.instanceId").exists());
        mvc.perform(post("/api/v1/admin/readiness/down")).andExpect(status().isOk());
        mvc.perform(get("/actuator/health/readiness")).andExpect(status().isServiceUnavailable());
        mvc.perform(post("/api/v1/admin/readiness/up"));
        mvc.perform(post("/api/v1/admin/liveness/down"));
        mvc.perform(get("/actuator/health/liveness")).andExpect(status().isServiceUnavailable());
        mvc.perform(post("/api/v1/admin/liveness/up"));
        mvc.perform(get("/actuator/prometheus")).andExpect(status().isOk());
    }
}
