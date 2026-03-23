class AppConfig {
  static const supabaseUrl     = 'https://wxynircevictuhauxceo.supabase.co';
  static const supabaseAnonKey = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Ind4eW5pcmNldmljdHVoYXV4Y2VvIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzM1NzQwMjAsImV4cCI6MjA4OTE1MDAyMH0.YysAtoCpme04Y780sI4unUEnZcZfyUOVc82P0V22z2g';
  static const deepLinkScheme  = 'io.stockpharm360';
  static const deepLinkHost    = 'login-callback';

  // Shop info
  static const shopName    = 'New Charu Medicos';
  static const shopAddress = 'A-854, Jwalapuri, Camp No.4, New Delhi-110087';
  static const shopPhone   = '8700227153';
  static const shopEmail   = 'karanarora5456@gmail.com';
  static const drugLicense = 'DL-NGJ-131713';
  static const gstNumber   = '07AABCU9603R1ZV';

  // Admin / exempt account
  static const exemptEmail = 'karanarora5456@gmail.com';

  // EmailJS
  static const emailJsServiceId  = 'service_qzwyq0w';
  static const emailJsTemplateId = 'template_9nx8z3s';
  static const emailJsPublicKey  = 'vZUKI1u3nAABXzHq6';
  static const emailJsApiUrl     = 'https://api.emailjs.com/api/v1.0/email/send';
  static const otpExpiryMinutes  = 10;

  // Razorpay
  static const razorpayKeyId = String.fromEnvironment('RAZORPAY_KEY_ID', defaultValue: 'rzp_test_placeholder');

  // Gemini AI
  static const geminiApiKey = 'AIzaSyD70fLnZGBTzM4SanSzHzccmWvjO6CeonA';
  // Gemini API - try multiple models for compatibility
  static const geminiUrl    = 'https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash-latest:generateContent';
  static const geminiUrl2   = 'https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent';
  static const geminiApiUrl = geminiUrl; // alias so ai_service.dart compiles

  // Printer
  static const defaultPaperWidth = 58;

  // Plans
  static const freePlanInvoiceLimit = 10;
  static const proMonthlyPrice      = 100;
  static const aiRateLimitPerHour   = 20;
  static const proAiCreditsPerMonth = 40;
}

class PlanInfo {
  final String id, name, price, description;
  final List<String> features;
  final bool recommended;
  const PlanInfo({required this.id, required this.name, required this.price,
      required this.description, required this.features, this.recommended = false});
}

const kPlans = [
  PlanInfo(id:'free', name:'Free', price:'₹0', description:'Get started',
      features:['Stock management','Expiry tracking','Max ${AppConfig.freePlanInvoiceLimit} invoices/month']),
  PlanInfo(id:'pro',  name:'Pro',  price:'₹100/mo', description:'For growing pharmacies',
      recommended: true,
      features:['Everything in Free','Unlimited invoices','Credit ledger',
        'Purchase ledger','Reports','Employee tracking','${AppConfig.proAiCreditsPerMonth} AI credits/month']),
];

class AiPackInfo {
  final String id, name, price; final int credits;
  const AiPackInfo({required this.id, required this.name, required this.price, required this.credits});
}
const kAiPacks = [
  AiPackInfo(id:'starter', name:'Starter', price:'₹149', credits:150),
  AiPackInfo(id:'growth',  name:'Growth',  price:'₹350', credits:400),
  AiPackInfo(id:'power',   name:'Power',   price:'₹499', credits:800),
  AiPackInfo(id:'pro_ai',  name:'Pro AI',  price:'₹899', credits:1500),
];
const kAiPackPrices = {'starter':149, 'growth':350, 'power':499, 'pro_ai':899};
