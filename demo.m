%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
% test the V3 object

clear
clc


% sim parameters
numActions = 100;
swapSize = 50;
orderBias = 0.5;  % [down -> up]

% action biases
swapBias = 0.9;
addBias = 0.07;
removeBias = 0.03;
biasSum = cumsum([swapBias,addBias,removeBias]);


% pool parameters
tickSpacing = 0.0001;
feeSize = 0.05;
initial_price = 0.1;
initial_liquidity = 0.01;


% set up pool
fprintf('initializing pool...\n')
%V3 = V3i();
V3 = ConLiq_IntFees_Class();
V3.initializePool(tickSpacing,feeSize,initial_price,initial_liquidity)
V3.printStuff = 1;
V3.plotJourney = 1;

% initial user positions
pricePositions = [ 0.000010, 10000.00,  10, 1;
                   0.20,  0.90,  50, 2;
                   0.70,  2.00, 70, 3; 
                   0.50,  1.70,  80, 4;
                   1.50,  7.00, 20, 5;
                   0.15,  1.85,  40, 6];




userPositions = V3.tickifyPricePositions(pricePositions);
pricePositions = V3.priceifyUserPositions(userPositions);
%userPositions = [userPositions,userIDs];



% load up the user positions
fprintf('loading up user positions...\n')
V3.loadUpUserPositions(userPositions)
fprintf('total price range: [%.3g,%.3g]\n',(V3.sqrtPriceMin)^2,(V3.sqrtPriceMax)^2)

% prep some things for the sim
priceLog = initial_price;
numActiveTicksLog = V3.numActiveTicks;
sqrtPriceUpperLim = sqrt(20);
sqrtPriceLowerLim = sqrt(1/20);


numSwaps = 0;
numAdds = 0;
numRemoves = 0;

% --------------------------------------------------------------- %
%                         RANDOM SWAPS                            %
% --------------------------------------------------------------- %
s = 1;
while s<=numActions

    if mod(s,100)==0
        fprintf('s=%g/%g\n',s,numActions)
    end

    if V3.printStuff
    fprintf('\n---------------------- [%g] -----------------------\n',s)
    end
    
    act = rand(1);
    if act<biasSum(1)      
        r = floor(orderBias+rand(1));
        zeroForOne = 1-r;
        if zeroForOne
            if V3.printStuff
                fprintf('going down\n')
            end
            sqrtPriceLim = sqrtPriceLowerLim;
        else
            if V3.printStuff
                fprintf('going up\n')
            end
            sqrtPriceLim = sqrtPriceUpperLim;
        end
        
        delta_in = swapSize*rand(1);
        sqrtP1 = V3.sqrtPrice_curr;
        [delta_out,refund] = V3.swap(zeroForOne,delta_in,sqrtPriceLim);
        sqrtP2 = V3.sqrtPrice_curr;
        priceLog = [priceLog;sqrtP2^2];        
        [token0,token1] = V3.findSwapDeltas(sqrtP1,sqrtP2);
        [X,Y] = V3.computeReserves();
        if V3.printStuff
            fprintf('total journey: %g -> %g\n',sqrtP1^2,sqrtP2^2)
            fprintf('reserves (computed val): [%.4f,%.4f]\n',X,Y)
            fprintf('reserves (stored value): [%.4f,%.4f]\n\n',V3.reserves0,V3.reserves1)
        end
        numSwaps = numSwaps+1;
    elseif act<biasSum(2)
        if V3.printStuff
        fprintf('\n %%%%%%%%%%%%%%%% ADD LP %%%%%%%%%%%%%%%%%%%%%%%%%\n')
        end
        %pricePosition = [0.6,4.0,12,7];
        center = normrnd(0,1);
        width = abs(normrnd(0,1));
        pa = exp(center-width/2);
        pb = exp(center+width/2);
        L = 10*rand(1);
        ID = max(V3.userPositions(:,4))+1;
        pricePosition = [pa,pb,L,ID];
        userPosition = V3.tickifyPricePositions(pricePosition);
        [token0,token1] = V3.addLP(userPosition);        
        [X,Y] = V3.computeReserves();
        if V3.printStuff
        fprintf('(add liquidity %g to range [%g,%g])\n\n',pricePosition(3),...
                                            pricePosition(1),pricePosition(2))        
        fprintf('guy added: [%g,%g]\n',token0,token1)
        fprintf('reserves: [%.4f,%.4f]\n',X,Y)
        fprintf('reserves: [%.4f,%.4f]\n\n',V3.reserves0,V3.reserves1)
        end
        numAdds = numAdds+1;
        %pause(5)
    else
        % remove an LP
        if length(V3.userPositions(:,1))>2
            if V3.printStuff
            fprintf('\n %%%%%%%%%%%%%%%% REMOVE LP %%%%%%%%%%%%%%%%%%%%%%%%%\n')
            end
            userIdx = 1+randi(length(V3.userPositions(:,4))-1);
            if V3.printStuff
            fprintf('(remove liquidity %g to range [%g,%g])\n',V3.userPositions(userIdx,3),...
                                        V3.tickToSqrtPrice(V3.userPositions(userIdx,1))^2,...
                                        V3.tickToSqrtPrice(V3.userPositions(userIdx,2))^2)
            end
            [token0,token1] = V3.removeLP(userIdx);
            [X,Y] = V3.computeReserves();
            if V3.printStuff
                fprintf('guy gets: [%g,%g]\n\n',token0,token1)        
                fprintf('reserves: [%.4f,%.4f]\n',X,Y)
                fprintf('reserves: [%.4f,%.4f]\n\n',V3.reserves0,V3.reserves1)
            end
            numRemoves = numRemoves+1;
        %pause(5)
        else
            %fprintf('failed remove, only one user\n')
        end
    end

    s = s+1;
    if (isnan(V3.liquidity_curr))||(V3.liquidity_curr==Inf)
        s=numActions+1;
        fprintf('------------- HALTED ----------\n')
        fprintf('price(min/max)=[%g,%g]\n',V3.sqrtPriceMin^2,V3.sqrtPriceMax^2)
        fprintf('current price=%g\n',V3.sqrtPrice_curr^2)
    end

    numActiveTicksLog = [numActiveTicksLog;V3.numActiveTicks];

end




fprintf('\n')


fprintf('swaps=%g\n',numSwaps)
fprintf('adds=%g\n',numAdds)
fprintf('removes=%g\n',numRemoves)


[X,Y] = V3.computeReserves();
fprintf('reserves (computed val): [%.4f,%.4f]\n',X,Y)
fprintf('reserves (stored value): [%.4f,%.4f]\n\n',V3.reserves0,V3.reserves1)
      

check = round(abs(X-V3.reserves0)+abs(Y-V3.reserves1),10);
fprintf('check=%g\n',check)



fprintf('\n -----------------  done -------------- \n\n')




%{
figure(2)
clf
hold on
plot([1,length(priceLog)],[log(V3.sqrtPriceMin^2),log(V3.sqrtPriceMin^2)],'linewidth',2,'color','k')
plot([1,length(priceLog)],[log(V3.sqrtPriceMax^2),log(V3.sqrtPriceMax^2)],'linewidth',2,'color','k')
plot(log(priceLog),'linewidth',2,'color','g')
hold off


figure(3)
clf
plot(numActiveTicksLog,'linewidth',2,'color','b')
%}



