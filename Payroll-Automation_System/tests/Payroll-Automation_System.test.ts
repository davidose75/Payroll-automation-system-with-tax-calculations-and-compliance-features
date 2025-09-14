import { describe, it, expect, beforeEach, vi } from 'vitest'

// Mock Clarity contract interaction functions
const mockClarityContract = {
  callPublicFunction: vi.fn(),
  callReadOnlyFunction: vi.fn(),
  deployContract: vi.fn(),
}

// Mock contract state
let contractState = {
  employees: new Map(),
  payrollPeriods: new Map(),
  payrollRecords: new Map(),
  currentPeriod: 0,
  minWage: 1500,
  taxBrackets: new Map([
    [1, { rate: 1000, description: "Low income - 10%" }],
    [2, { rate: 1200, description: "Lower middle - 12%" }],
    [3, { rate: 2200, description: "Middle income - 22%" }],
  ])
}

// Helper functions to simulate contract calls
const addEmployee = async (employee, name, employeeId, salary, department, taxBracket) => {
  if (contractState.employees.has(employee)) {
    throw new Error('Employee already exists')
  }
  if (salary < contractState.minWage) {
    throw new Error('Salary below minimum wage')
  }
  
  contractState.employees.set(employee, {
    name,
    employeeId,
    salary,
    department,
    taxBracket,
    isActive: true,
    hireDate: Date.now(),
    lastPayPeriod: 0
  })
  return { success: true }
}

const calculateTaxes = (grossPay, taxBracket) => {
  const taxRate = contractState.taxBrackets.get(taxBracket)?.rate || 1000
  const federalTax = Math.floor((grossPay * taxRate) / 10000)
  const stateTax = Math.floor((grossPay * 500) / 10000) // 5%
  const socialSecurity = Math.floor((grossPay * 620) / 10000) // 6.2%
  const medicare = Math.floor((grossPay * 145) / 10000) // 1.45%
  
  return {
    federalTax,
    stateTax,
    socialSecurity,
    medicare,
    totalTax: federalTax + stateTax + socialSecurity + medicare
  }
}

const processEmployeePayroll = async (employee, period) => {
  const employeeData = contractState.employees.get(employee)
  if (!employeeData) {
    throw new Error('Employee not found')
  }
  
  const grossPay = employeeData.salary
  const taxes = calculateTaxes(grossPay, employeeData.taxBracket)
  const netPay = grossPay - taxes.totalTax
  
  const recordKey = `${employee}-${period}`
  contractState.payrollRecords.set(recordKey, {
    grossPay,
    ...taxes,
    netPay,
    isPaid: false,
    paymentTimestamp: 0
  })
  
  return {
    gross: grossPay,
    taxes: taxes.totalTax,
    net: netPay
  }
}

const createPayrollPeriod = async (startTimestamp, endTimestamp) => {
  if (endTimestamp <= startTimestamp) {
    throw new Error('Invalid period')
  }
  
  const newPeriod = contractState.currentPeriod + 1
  contractState.payrollPeriods.set(newPeriod, {
    startTimestamp,
    endTimestamp,
    isProcessed: false,
    totalGross: 0,
    totalTaxes: 0,
    totalNet: 0,
    employeeCount: 0
  })
  contractState.currentPeriod = newPeriod
  return newPeriod
}

describe('Payroll Smart Contract Tests', () => {
  beforeEach(() => {
    // Reset contract state before each test
    contractState.employees.clear()
    contractState.payrollPeriods.clear()
    contractState.payrollRecords.clear()
    contractState.currentPeriod = 0
  })

  describe('Employee Management', () => {
    it('should add a new employee successfully', async () => {
      const result = await addEmployee(
        'SP1EMPLOYEE',
        'John Doe',
        1,
        5000, // $50 in microSTX
        'Engineering',
        2
      )
      
      expect(result.success).toBe(true)
      expect(contractState.employees.has('SP1EMPLOYEE')).toBe(true)
      
      const employee = contractState.employees.get('SP1EMPLOYEE')
      expect(employee.name).toBe('John Doe')
      expect(employee.salary).toBe(5000)
      expect(employee.department).toBe('Engineering')
      expect(employee.taxBracket).toBe(2)
    })

    it('should reject employee with salary below minimum wage', async () => {
      await expect(
        addEmployee('SP1EMPLOYEE', 'John Doe', 1, 1000, 'Engineering', 1)
      ).rejects.toThrow('Salary below minimum wage')
    })

    it('should reject duplicate employee', async () => {
      await addEmployee('SP1EMPLOYEE', 'John Doe', 1, 5000, 'Engineering', 2)
      
      await expect(
        addEmployee('SP1EMPLOYEE', 'Jane Doe', 2, 6000, 'Marketing', 2)
      ).rejects.toThrow('Employee already exists')
    })
  })

  describe('Tax Calculations', () => {
    it('should calculate taxes correctly for different brackets', () => {
      const grossPay = 10000 // $100
      
      // Test tax bracket 1 (10%)
      const taxes1 = calculateTaxes(grossPay, 1)
      expect(taxes1.federalTax).toBe(1000) // 10%
      expect(taxes1.stateTax).toBe(500)    // 5%
      expect(taxes1.socialSecurity).toBe(620) // 6.2%
      expect(taxes1.medicare).toBe(145)    // 1.45%
      expect(taxes1.totalTax).toBe(2265)
      
      // Test tax bracket 3 (22%)
      const taxes3 = calculateTaxes(grossPay, 3)
      expect(taxes3.federalTax).toBe(2200) // 22%
      expect(taxes3.totalTax).toBe(3465)
    })

    it('should handle invalid tax bracket gracefully', () => {
      const grossPay = 10000
      const taxes = calculateTaxes(grossPay, 99) // Invalid bracket
      expect(taxes.federalTax).toBe(1000) // Should default to 10%
    })
  })

  describe('Payroll Processing', () => {
    beforeEach(async () => {
      // Add test employee
      await addEmployee('SP1EMPLOYEE', 'John Doe', 1, 10000, 'Engineering', 2)
    })

    it('should process employee payroll correctly', async () => {
      const period = await createPayrollPeriod(Date.now(), Date.now() + 86400000)
      const result = await processEmployeePayroll('SP1EMPLOYEE', period)
      
      expect(result.gross).toBe(10000)
      expect(result.taxes).toBe(2465) // 12% + 5% + 6.2% + 1.45%
      expect(result.net).toBe(7535)
      
      const recordKey = `SP1EMPLOYEE-${period}`
      expect(contractState.payrollRecords.has(recordKey)).toBe(true)
    })

    it('should reject payroll processing for non-existent employee', async () => {
      const period = await createPayrollPeriod(Date.now(), Date.now() + 86400000)
      
      await expect(
        processEmployeePayroll('SP1NONEXISTENT', period)
      ).rejects.toThrow('Employee not found')
    })
  })

  describe('Payroll Periods', () => {
    it('should create payroll period successfully', async () => {
      const startTime = Date.now()
      const endTime = startTime + 86400000 // 1 day later
      
      const periodId = await createPayrollPeriod(startTime, endTime)
      
      expect(periodId).toBe(1)
      expect(contractState.currentPeriod).toBe(1)
      expect(contractState.payrollPeriods.has(1)).toBe(true)
      
      const period = contractState.payrollPeriods.get(1)
      expect(period.startTimestamp).toBe(startTime)
      expect(period.endTimestamp).toBe(endTime)
      expect(period.isProcessed).toBe(false)
    })

    it('should reject invalid payroll period', async () => {
      const startTime = Date.now()
      const endTime = startTime - 1000 // End before start
      
      await expect(
        createPayrollPeriod(startTime, endTime)
      ).rejects.toThrow('Invalid period')
    })
  })

  describe('Integration Tests', () => {
    it('should handle complete payroll workflow', async () => {
      // Add multiple employees
      await addEmployee('SP1EMP1', 'Alice Johnson', 1, 8000, 'Engineering', 2)
      await addEmployee('SP1EMP2', 'Bob Smith', 2, 12000, 'Marketing', 3)
      
      // Create payroll period
      const period = await createPayrollPeriod(Date.now(), Date.now() + 86400000)
      
      // Process payroll for both employees
      const result1 = await processEmployeePayroll('SP1EMP1', period)
      const result2 = await processEmployeePayroll('SP1EMP2', period)
      
      // Verify results
      expect(result1.gross).toBe(8000)
      expect(result1.net).toBe(result1.gross - result1.taxes)
      
      expect(result2.gross).toBe(12000)
      expect(result2.net).toBe(result2.gross - result2.taxes)
      
      // Verify payroll records exist
      expect(contractState.payrollRecords.has(`SP1EMP1-${period}`)).toBe(true)
      expect(contractState.payrollRecords.has(`SP1EMP2-${period}`)).toBe(true)
    })
  })
})