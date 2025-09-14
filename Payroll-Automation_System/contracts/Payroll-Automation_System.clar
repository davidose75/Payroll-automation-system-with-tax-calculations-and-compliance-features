;; Payroll Automation System with Tax Calculations and Compliance
;; Uses timestamp-based approach instead of block height

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_EMPLOYEE_NOT_FOUND (err u101))
(define-constant ERR_EMPLOYEE_EXISTS (err u102))
(define-constant ERR_INVALID_AMOUNT (err u103))
(define-constant ERR_INSUFFICIENT_FUNDS (err u104))
(define-constant ERR_INVALID_TAX_RATE (err u105))
(define-constant ERR_PAYROLL_ALREADY_PROCESSED (err u106))
(define-constant ERR_INVALID_PERIOD (err u107))
(define-constant ERR_COMPLIANCE_VIOLATION (err u108))

;; Data Variables
(define-data-var contract-owner principal CONTRACT_OWNER)
(define-data-var current-payroll-period uint u0)
(define-data-var min-wage uint u1500) ;; Minimum wage in microSTX
(define-data-var compliance-enabled bool true)

;; Employee structure
(define-map employees
  principal
  {
    name: (string-ascii 50),
    employee-id: uint,
    salary: uint,
    department: (string-ascii 30),
    tax-bracket: uint,
    is-active: bool,
    hire-date: uint,
    last-pay-period: uint
  }
)

;; Tax brackets (rate per 10000, so 1500 = 15%)
(define-map tax-brackets
  uint
  {
    rate: uint,
    description: (string-ascii 50)
  }
)

;; Payroll periods
(define-map payroll-periods
  uint
  {
    start-timestamp: uint,
    end-timestamp: uint,
    is-processed: bool,
    total-gross: uint,
    total-taxes: uint,
    total-net: uint,
    employee-count: uint
  }
)

;; Individual payroll records
(define-map payroll-records
  {employee: principal, period: uint}
  {
    gross-pay: uint,
    federal-tax: uint,
    state-tax: uint,
    social-security: uint,
    medicare: uint,
    net-pay: uint,
    is-paid: bool,
    payment-timestamp: uint
  }
)

;; Compliance records
(define-map compliance-reports
  uint
  {
    period: uint,
    total-employees: uint,
    total-wages: uint,
    total-taxes-withheld: uint,
    report-timestamp: uint,
    is-submitted: bool
  }
)

;; Department budgets
(define-map department-budgets
  (string-ascii 30)
  {
    allocated-budget: uint,
    spent-budget: uint,
    remaining-budget: uint
  }
)

;; Initialize tax brackets
(define-private (initialize-tax-brackets)
  (begin
    (map-set tax-brackets u1 {rate: u1000, description: "Low income - 10%"})
    (map-set tax-brackets u2 {rate: u1200, description: "Lower middle - 12%"})
    (map-set tax-brackets u3 {rate: u2200, description: "Middle income - 22%"})
    (map-set tax-brackets u4 {rate: u2400, description: "Upper middle - 24%"})
    (map-set tax-brackets u5 {rate: u3200, description: "High income - 32%"})
    (map-set tax-brackets u6 {rate: u3500, description: "Highest income - 35%"})
    true
  )
)

;; Administrative functions
(define-public (set-contract-owner (new-owner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (var-set contract-owner new-owner)
    (ok true)
  )
)

(define-public (set-minimum-wage (new-min-wage uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (> new-min-wage u0) ERR_INVALID_AMOUNT)
    (var-set min-wage new-min-wage)
    (ok true)
  )
)

(define-public (toggle-compliance (enabled bool))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (var-set compliance-enabled enabled)
    (ok true)
  )
)

;; Employee management
(define-public (add-employee 
  (employee principal) 
  (name (string-ascii 50))
  (employee-id uint)
  (salary uint)
  (department (string-ascii 30))
  (tax-bracket uint)
)
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? employees employee)) ERR_EMPLOYEE_EXISTS)
    (asserts! (>= salary (var-get min-wage)) ERR_INVALID_AMOUNT)
    (asserts! (and (>= tax-bracket u1) (<= tax-bracket u6)) ERR_INVALID_TAX_RATE)
    
    (map-set employees employee {
      name: name,
      employee-id: employee-id,
      salary: salary,
      department: department,
      tax-bracket: tax-bracket,
      is-active: true,
      hire-date: stacks-block-height, ;; Using block height as timestamp proxy
      last-pay-period: u0
    })
    (ok true)
  )
)

(define-public (update-employee-salary (employee principal) (new-salary uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (>= new-salary (var-get min-wage)) ERR_INVALID_AMOUNT)
    
    (match (map-get? employees employee)
      employee-data
      (begin
        (map-set employees employee (merge employee-data {salary: new-salary}))
        (ok true)
      )
      ERR_EMPLOYEE_NOT_FOUND
    )
  )
)

(define-public (deactivate-employee (employee principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    
    (match (map-get? employees employee)
      employee-data
      (begin
        (map-set employees employee (merge employee-data {is-active: false}))
        (ok true)
      )
      ERR_EMPLOYEE_NOT_FOUND
    )
  )
)

;; Department budget management
(define-public (set-department-budget (department (string-ascii 30)) (budget uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (> budget u0) ERR_INVALID_AMOUNT)
    
    (map-set department-budgets department {
      allocated-budget: budget,
      spent-budget: u0,
      remaining-budget: budget
    })
    (ok true)
  )
)

;; Payroll period management
(define-public (create-payroll-period (start-timestamp uint) (end-timestamp uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (asserts! (> end-timestamp start-timestamp) ERR_INVALID_PERIOD)
    
    (let ((new-period (+ (var-get current-payroll-period) u1)))
      (map-set payroll-periods new-period {
        start-timestamp: start-timestamp,
        end-timestamp: end-timestamp,
        is-processed: false,
        total-gross: u0,
        total-taxes: u0,
        total-net: u0,
        employee-count: u0
      })
      (var-set current-payroll-period new-period)
      (ok new-period)
    )
  )
)

;; Tax calculation functions
(define-private (calculate-federal-tax (gross-pay uint) (tax-bracket uint))
  (match (map-get? tax-brackets tax-bracket)
    tax-info
    (/ (* gross-pay (get rate tax-info)) u10000)
    u0
  )
)

(define-private (calculate-state-tax (gross-pay uint))
  ;; Simplified state tax at 5%
  (/ (* gross-pay u500) u10000)
)

(define-private (calculate-social-security (gross-pay uint))
  ;; Social Security at 6.2%
  (let ((ss-rate u620))
    (/ (* gross-pay ss-rate) u10000)
  )
)

(define-private (calculate-medicare (gross-pay uint))
  ;; Medicare at 1.45%
  (let ((medicare-rate u145))
    (/ (* gross-pay medicare-rate) u10000)
  )
)

;; Process individual payroll
(define-public (process-employee-payroll (employee principal) (period uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    
    (match (map-get? employees employee)
      employee-data
      (let (
        (gross-pay (get salary employee-data))
        (federal-tax (calculate-federal-tax gross-pay (get tax-bracket employee-data)))
        (state-tax (calculate-state-tax gross-pay))
        (social-security (calculate-social-security gross-pay))
        (medicare (calculate-medicare gross-pay))
        (total-taxes (+ federal-tax (+ state-tax (+ social-security medicare))))
        (net-pay (- gross-pay total-taxes))
      )
        (asserts! (get is-active employee-data) ERR_EMPLOYEE_NOT_FOUND)
        (asserts! (is-none (map-get? payroll-records {employee: employee, period: period})) ERR_PAYROLL_ALREADY_PROCESSED)
        
        ;; Check compliance if enabled
        (asserts! (or (not (var-get compliance-enabled)) 
                     (>= gross-pay (var-get min-wage))) ERR_COMPLIANCE_VIOLATION)
        
        ;; Record payroll calculation
        (map-set payroll-records {employee: employee, period: period} {
          gross-pay: gross-pay,
          federal-tax: federal-tax,
          state-tax: state-tax,
          social-security: social-security,
          medicare: medicare,
          net-pay: net-pay,
          is-paid: false,
          payment-timestamp: u0
        })
        
        ;; Update employee's last pay period
        (map-set employees employee (merge employee-data {last-pay-period: period}))
        
        (ok {
          gross: gross-pay,
          taxes: total-taxes,
          net: net-pay
        })
      )
      ERR_EMPLOYEE_NOT_FOUND
    )
  )
)

;; Pay employee (simplified - in real implementation would transfer STX)
(define-public (pay-employee (employee principal) (period uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    
    (match (map-get? payroll-records {employee: employee, period: period})
      payroll-data
      (begin
        (asserts! (not (get is-paid payroll-data)) ERR_PAYROLL_ALREADY_PROCESSED)
        
        ;; Update payroll record as paid
        (map-set payroll-records {employee: employee, period: period}
          (merge payroll-data {
            is-paid: true,
            payment-timestamp: stacks-block-height ;; Using block height as timestamp
          })
        )
        
        ;; Update department budget
        (match (map-get? employees employee)
          employee-data
          (let ((dept (get department employee-data)))
            (match (map-get? department-budgets dept)
              budget-data
              (map-set department-budgets dept {
                allocated-budget: (get allocated-budget budget-data),
                spent-budget: (+ (get spent-budget budget-data) (get net-pay payroll-data)),
                remaining-budget: (- (get remaining-budget budget-data) (get net-pay payroll-data))
              })
              true
            )
          )
          true
        )
        
        (ok (get net-pay payroll-data))
      )
      ERR_EMPLOYEE_NOT_FOUND
    )
  )
)

;; Compliance and reporting
(define-public (generate-compliance-report (period uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    
    (match (map-get? payroll-periods period)
      period-data
      (let ((report-id (+ period u1000))) ;; Simple report ID generation
        (map-set compliance-reports report-id {
          period: period,
          total-employees: (get employee-count period-data),
          total-wages: (get total-gross period-data),
          total-taxes-withheld: (get total-taxes period-data),
          report-timestamp: stacks-block-height,
          is-submitted: false
        })
        (ok report-id)
      )
      ERR_INVALID_PERIOD
    )
  )
)

(define-public (submit-compliance-report (report-id uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    
    (match (map-get? compliance-reports report-id)
      report-data
      (begin
        (map-set compliance-reports report-id 
          (merge report-data {is-submitted: true})
        )
        (ok true)
      )
      ERR_INVALID_PERIOD
    )
  )
)

;; Read-only functions
(define-read-only (get-employee (employee principal))
  (map-get? employees employee)
)

(define-read-only (get-payroll-record (employee principal) (period uint))
  (map-get? payroll-records {employee: employee, period: period})
)

(define-read-only (get-payroll-period (period uint))
  (map-get? payroll-periods period)
)

(define-read-only (get-department-budget (department (string-ascii 30)))
  (map-get? department-budgets department)
)

(define-read-only (get-compliance-report (report-id uint))
  (map-get? compliance-reports report-id)
)

(define-read-only (get-current-period)
  (var-get current-payroll-period)
)

(define-read-only (get-tax-bracket-info (bracket uint))
  (map-get? tax-brackets bracket)
)

;; Batch processing function
(define-public (process-batch-payroll (employees-list (list 50 principal)) (period uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_UNAUTHORIZED)
    (ok (map process-single-employee employees-list))
  )
)

(define-private (process-single-employee (employee principal))
  (process-employee-payroll employee (var-get current-payroll-period))
)

;; Initialize contract
(initialize-tax-brackets)