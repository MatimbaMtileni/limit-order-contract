{-# LANGUAGE DataKinds #-}
{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE TemplateHaskell #-}

module LimitOrder.Types where

import Plutus.V2.Ledger.Api
import PlutusTx
import PlutusTx.Prelude hiding (Semigroup(..), unless)
import GHC.Generics (Generic)
import Data.Aeson (FromJSON, ToJSON)
import Prelude (Show)

-- Order side: Buy or Sell
data OrderSide = Buy | Sell
    deriving (Show, Eq, Generic, FromJSON, ToJSON)

PlutusTx.unstableMakeIsData ''OrderSide
PlutusTx.makeLift ''OrderSide

-- Time in force options
data TimeInForce = GTC | GTD | IOC | FOK  
    deriving (Show, Eq, Generic, FromJSON, ToJSON)

PlutusTx.unstableMakeIsData ''TimeInForce
PlutusTx.makeLift ''TimeInForce

-- Order Datum
data OrderDatum = OrderDatum
    { odOwner :: PubKeyHash          
    , odBase :: AssetClass            
    , odQuote :: AssetClass           
    , odSide :: OrderSide            
    , odLimitNum :: Integer           
    , odLimitDen :: Integer           
    , odQuantity :: Integer           
    , odRemaining :: Integer          
    , odTimeInForce :: TimeInForce    
    , odExpiration :: Maybe POSIXTime 
    , odPartialFill :: Bool           
    , odFeeBps :: Integer             
    , odFeeRecipient :: PubKeyHash    
    }
    deriving (Show, Generic)

PlutusTx.unstableMakeIsData ''OrderDatum
PlutusTx.makeLift ''OrderDatum

-- Redeemer actions
data OrderAction 
    = Fill 
        { fillAmount :: Integer      
        , fillPriceNum :: Integer     
        , fillPriceDen :: Integer     
        , fillFeeRebate :: Integer    
        }
    | Cancel
    | Update
        { updateRemaining :: Integer  
        , updateFeeRebate :: Integer 
        }
    deriving (Show, Generic)

PlutusTx.unstableMakeIsData ''OrderAction
PlutusTx.makeLift ''OrderAction

-- Order parameters
data OrderParams = OrderParams
    { opFeeRecipient :: PubKeyHash    
    , opMinOrderValue :: Integer      
    , opMaxFeeBps :: Integer          
    }
    deriving (Show, Generic)

PlutusTx.unstableMakeIsData ''OrderParams
PlutusTx.makeLift ''OrderParams

-- Fill result
data FillResult = FillResult
    { frBaseAmount :: Integer         
    , frQuoteAmount :: Integer        
    , frFeeAmount :: Integer          
    , frRemainingAfter :: Integer     
    }
    deriving (Show, Generic)

-- Order status
data OrderStatus = 
      Active
    | PartiallyFilled
    | FullyFilled
    | Cancelled
    | Expired
    deriving (Show, Eq, Generic, FromJSON, ToJSON)